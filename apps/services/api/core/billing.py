"""Justificatifs non fiscaux de mouvements vérifiés, comptabilisés en XOF."""

from base64 import b64encode
import csv
from hashlib import sha256
from io import StringIO
import re

from django.db.models import F, OuterRef, Subquery, Value

from .common import audit, limit, now, require
from .family_budget import period
from .models import Event, Settlement, PlanRefund
from .settlements import verified

ADMIN = "admin/billing"
MINE = "me/billing"
ROUTES = {ADMIN: "GET", MINE: "GET"}
PAGE = 20
MAX_CSV = 5000


def _entries(owner, start, end, kind):
    """One SQL snapshot, including credits for receipts from previous periods."""
    from .subscription_monitor import verified_payments

    lessons = verified(False)
    plans = verified_payments()
    if owner is not None:
        lessons = lessons.filter(booking__quote__parent=owner)
        plans = plans.filter(enrollment__owner=owner)
    evidence = (
        Event.objects.filter(
            resource=OuterRef("booking_id"),
            actor__isnull=True,
            recipient_id=OuterRef("booking__quote__parent_id"),
            action="Confirmé par Jèko",
        )
        .order_by("created")
        .values("created")[:1]
    )
    returns = (
        Settlement.objects.filter(
            checkout__in=lessons,
            refund__state="confirmed",
            refund__checkout_id=F("checkout_id"),
            amount=F("refund__amount"),
            amount__lte=F("checkout__amount"),
            commission=0,
        )
        .exclude(external_hash="")
        .exclude(evidence_hash="")
    )

    def lines(rows, date, channel, category, origin="pk"):
        return (
            rows.annotate(
                issued=date,
                channel=F(channel),
                category=Value(category),
                origin=F(origin),
            )
            .filter(issued__gte=start, issued__lt=end)
            .values("id", "amount", "issued", "channel", "category", "origin")
        )

    receipt = lines(lessons, Subquery(evidence), "method", "lesson")
    subscription = lines(plans, F("paid_at"), "method", "subscription")
    credit = lines(returns, F("created"), "checkout__method", "credit", "checkout_id")
    plan_returns = (
        PlanRefund.objects.filter(
            state="confirmed",
            payment__in=plans,
            confirmed_at__isnull=False,
            amount__gt=0,
            amount__lte=F("payment__amount"),
            external_hash__isnull=False,
            evidence_hash__isnull=False,
        )
        .exclude(external_hash="")
        .exclude(evidence_hash="")
    )
    plan_credit = lines(
        plan_returns, F("confirmed_at"), "payment__method", "plan_credit", "payment_id"
    )
    if kind == "all":
        rows = receipt.union(subscription, credit, plan_credit, all=True)
    elif kind == "receipt":
        rows = receipt.union(subscription, all=True)
    else:
        rows = credit.union(plan_credit, all=True)
    return rows.order_by("-issued", "category", "id").iterator(chunk_size=500)


def _number(category, pk):
    # Stable across key rotations. Never used as authorization to fetch a row.
    fingerprint = sha256(f"minprof/{category}/{pk}".encode()).hexdigest()[:24].upper()
    return ("A-" if category in ("credit", "plan_credit") else "R-") + fingerprint


def _document(row):
    category = row["category"]
    credit = category in ("credit", "plan_credit")
    source = "subscription" if category in ("subscription", "plan_credit") else "lesson"
    return dict(
        number=_number(category, row["id"]),
        kind="credit" if credit else "receipt",
        source=source,
        created=row["issued"],
        amount=row["amount"],
        method=row["channel"],
        original=_number(source, row["origin"]) if credit else "",
    )


def handle(r, p, id, s, d):
    admin = p == ADMIN
    allowed = (
        (
            s.role == "admin"
            and s.owner.roles == ["admin"]
            and r.headers.get("X-Mobile") != "1"
        )
        if admin
        else s.role == "parent"
    )
    require(
        allowed and s.sms_verified and not s.owner.fixture,
        "Accès aux justificatifs interdit.",
        403,
    )
    q = r.query_params
    require(
        not d
        and set(q) <= {"month", "page", "kind", "export", "number"}
        and all(len(q.getlist(k)) == 1 for k in q)
    )
    stamp = now()
    month = q.get("month", stamp.strftime("%Y-%m"))
    start, end = period(month)
    kind = q.get("kind", "all")
    raw = q.get("page", "1")
    export = q.get("export", "")
    require(
        kind in {"all", "receipt", "credit"} and re.fullmatch("[1-9][0-9]{0,5}", raw)
    )
    require(export in ("", "csv", "pdf") and ("number" in q) == (export == "pdf"))
    if export == "pdf":
        require(re.fullmatch(r"[RA]-[A-F0-9]{24}", q["number"]))
    limit(f"billing:{s.owner_id}", 60, 60)
    if export:
        limit(f"billing-exports:{s.owner_id}", 15, 60)
    page = int(raw)
    offset = (page - 1) * PAGE
    items = []
    totals = dict(receipts=0, credits=0, count=0)
    output = StringIO()
    if export == "csv":
        writer = csv.writer(output, delimiter=";")
        writer.writerow(
            [
                "Numéro",
                "Date UTC",
                "Nature",
                "Origine",
                "Mode",
                "Encaissement XOF",
                "Avoir XOF",
                "Reçu initial",
            ]
        )
    selected = None
    for row in _entries(None if admin else s.owner, start, end, kind):
        totals["count"] += 1
        credit = row["category"] in ("credit", "plan_credit")
        totals["credits" if credit else "receipts"] += row["amount"]
        visible = offset < totals["count"] <= offset + PAGE
        if not (visible or export):
            continue
        item = _document(row)
        if visible:
            items.append(item)
        if export == "pdf" and item["number"] == q["number"]:
            selected = item
        if export == "csv":
            require(
                totals["count"] <= MAX_CSV,
                "Export limité à 5 000 pièces. Filtrez par nature.",
                422,
            )
            writer.writerow(
                [
                    item["number"],
                    item["created"].isoformat(),
                    "Avoir" if credit else "Reçu",
                    "Cours" if item["source"] == "lesson" else "Abonnement",
                    item["method"],
                    0 if credit else item["amount"],
                    item["amount"] if credit else 0,
                    item["original"],
                ]
            )
    data = ""
    if export == "pdf":
        from .billing_pdf import render

        require(selected, "Justificatif introuvable.", 404)
        data = b64encode(render(selected)).decode("ascii")
    totals["net"] = totals["receipts"] - totals["credits"]
    audit(
        s.owner,
        {
            "": "Consultation des justificatifs",
            "csv": "Export CSV des justificatifs",
            "pdf": "Export PDF de justificatif",
        }[export],
        s.owner,
    )
    return dict(
        month=month,
        kind=kind,
        page=page,
        more=totals["count"] > offset + PAGE,
        items=items,
        totals=totals,
        csv=output.getvalue(),
        data=data,
        updated=stamp,
    )
