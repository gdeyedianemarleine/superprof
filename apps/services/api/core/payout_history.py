"""Relevés des reversements au jour de leur inscription au registre, heure d’Abidjan."""

import csv
import re
from base64 import b64encode
from datetime import UTC, datetime, timedelta
from io import StringIO
from uuid import UUID

from django.db.models import Count, Sum, Window

from .billing import MAX_CSV
from .common import audit, limit, now, require
from .models import Settlement
from .settlements import PAGE_SIZE, verified

ADMIN = "admin/payout-history"
MINE = "me/payout-history"
ROUTES = {ADMIN: "GET", MINE: "GET"}
PERIODS = ("day", "week", "month", "year")


def bounds(period, day):
    require(period in PERIODS and re.fullmatch(r"20[0-9]{2}-[0-9]{2}-[0-9]{2}", day))
    try:
        start = datetime.strptime(day, "%Y-%m-%d").replace(tzinfo=UTC)
    except ValueError:
        require(False, "Date invalide.")
    if period == "week":
        start -= timedelta(days=start.weekday())
        return start, start + timedelta(days=7)
    if period == "month":
        start = start.replace(day=1)
        return start, (start + timedelta(days=32)).replace(day=1)
    if period == "year":
        start = start.replace(month=1, day=1)
        return start, start.replace(year=start.year + 1)
    return start, start + timedelta(days=1)


def _line(row):
    # Ventiler le transport une seule fois, jamais au prorata d'un règlement partiel.
    gross = row["amount"] + row["commission"]
    price = row["checkout__booking__quote__price"]
    travel = price.get("travel")
    if not (
        gross == row["checkout__amount"]
        and type(travel) is int
        and 0 <= travel <= row["amount"]
        and price.get("course") == gross - travel
        and not price.get("discount")
        and not price.get("fee")
    ):
        travel = None
    return dict(
        number="V-" + row["id"].hex.upper(),
        created=row["created"].astimezone(UTC),
        lesson=row["checkout__booking__start"].astimezone(UTC),
        gross=gross,
        commission=row["commission"],
        paid=row["amount"],
        travel=travel,
    )


def _csv(rows):
    buf = StringIO()
    writer = csv.writer(buf, delimiter=";")
    writer.writerow(
        [
            "Référence",
            "Enregistré GMT",
            "Séance GMT",
            "Brut réparti XOF",
            "Commission XOF",
            "Net reversé XOF",
            "Dont transport XOF",
        ]
    )
    for index, row in enumerate(rows[: MAX_CSV + 1].iterator(chunk_size=250)):
        require(
            index < MAX_CSV, "Export limité à 5 000 mouvements. Réduisez la période."
        )
        item = _line(row)
        writer.writerow(
            [
                item["number"],
                item["created"].isoformat(),
                item["lesson"].isoformat(),
                item["gross"],
                item["commission"],
                item["paid"],
                item["travel"],
            ]
        )
    return buf.getvalue()


def _pdf(item):
    from .billing_pdf import document

    def money(n):
        return f"{n:,} F CFA".replace(",", " ")

    return document(
        "Relevé de reversement",
        [
            ("Référence", item["number"]),
            ("Enregistré le", item["created"].strftime("%d/%m/%Y à %H:%M GMT")),
            ("Séance du", item["lesson"].strftime("%d/%m/%Y à %H:%M GMT")),
            ("Brut réparti", money(item["gross"])),
            ("Commission", money(item["commission"])),
        ],
        "Net reversé",
        money(item["paid"]),
    )


def handle(r, p, id, s, d):
    admin = p == ADMIN
    allowed = (
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and r.headers.get("X-Mobile") != "1"
        if admin
        else s.role == "teacher"
    )
    require(allowed and s.sms_verified and not s.owner.fixture, "Accès interdit.", 403)
    q = r.query_params
    require(
        not d
        and set(q) <= {"date", "period", "page", "export", "number"}
        and all(len(q.getlist(k)) == 1 for k in q)
    )
    stamp = now().astimezone(UTC)
    period = q.get("period", "month")
    start, end = bounds(period, q.get("date", stamp.date().isoformat()))
    export = q.get("export", "")
    raw = q.get("page", "1")
    require(
        re.fullmatch("[1-9][0-9]{0,6}", raw)
        and export in ("", "csv", "pdf")
        and ("number" in q) == (export == "pdf")
        and not (export and "page" in q)
    )
    limit(f"payout-history:{s.owner_id}", 90, 60)
    if export:
        limit(f"payout-export:{s.owner_id}", 15, 60)

    checkouts = verified(False)
    if not admin:
        checkouts = checkouts.filter(booking__tutor=s.owner)
    rows = (
        Settlement.objects.filter(
            checkout__in=checkouts,
            refund__isnull=True,
            created__gte=start,
            created__lt=end,
            created__lte=stamp,
        )
        .exclude(evidence_hash="")
        .exclude(external_hash="")
        .values(
            "id",
            "created",
            "amount",
            "commission",
            "checkout__amount",
            "checkout__booking__start",
            "checkout__booking__quote__price",
        )
        .order_by("-created", "-id")
    )
    if export == "csv":
        csv_text = _csv(rows)
        audit(s.owner, "Export CSV des reversements", s.owner)
        return dict(csv=csv_text)
    if export == "pdf":
        require(re.fullmatch("V-[0-9A-F]{32}", q["number"]))
        row = rows.filter(pk=UUID(hex=q["number"][2:])).first()
        require(row is not None, "Justificatif introuvable.", 404)
        data = b64encode(_pdf(_line(row))).decode("ascii")
        audit(s.owner, "Export PDF de reversement", Settlement(pk=row["id"]))
        return dict(data=data)

    # Un seul instantané pour les totaux du filtre et le contenu de la page.
    page = int(raw)
    offset = (page - 1) * PAGE_SIZE
    result = list(
        rows.annotate(
            n=Window(Count("pk")),
            paid=Window(Sum("amount")),
            fees=Window(Sum("commission")),
        )[offset : offset + PAGE_SIZE]
    )
    require(result or page == 1, "Page introuvable.", 404)
    counts = result[0] if result else dict(n=0, paid=0, fees=0)
    totals = dict(
        count=counts["n"],
        commission=counts["fees"],
        paid=counts["paid"],
        gross=counts["fees"] + counts["paid"],
    )
    audit(s.owner, "Consultation du relevé de reversements", s.owner)
    return dict(
        start=start.date(),
        end=(end - timedelta(days=1)).date(),
        period=period,
        currency="XOF",
        page=page,
        more=offset + PAGE_SIZE < totals["count"],
        items=[_line(row) for row in result],
        totals=totals,
    )
