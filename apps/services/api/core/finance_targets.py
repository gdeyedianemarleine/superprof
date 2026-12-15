"""Objectifs mensuels en XOF, écart mesuré sur les commissions enregistrées."""

import re
from datetime import UTC, datetime

from django.db import IntegrityError, transaction
from django.db.models import Count, Sum
from django.db.models.functions import ExtractMonth

from .common import audit, limit, now, require
from .family_budget import period
from .budget_target_models import BudgetTarget
from .settlements import Settlement, verified

ROOT = "admin/finance-targets"
ROUTES = {ROOT: "GET POST"}
MAX = 999_999_999_999
STALE = "Budget modifié par une autre session. Actualisez avant de recommencer."


def _set_target(actor, body, today):
    require(set(body) == {"month", "amount", "version"})
    month = period(body["month"])[0].date()
    require(month >= today, "Le budget d’un mois clôturé est en lecture seule.", 409)
    amount, version = body["amount"], body["version"]
    require(type(amount) is int and 0 <= amount <= MAX)
    require(type(version) is int and version >= 0)
    record = BudgetTarget.objects.select_for_update().filter(month=month).first()
    require(version == (record.version if record else 0), STALE, 409)
    if record:
        before = record.amount
        if before == amount:
            return month.year
        record.amount = amount
        record.version += 1
        record.save(update_fields=["amount", "version", "updated"])
    else:
        before = 0
        require(amount > 0, "Indiquez un objectif supérieur à zéro.")
        try:
            with transaction.atomic():
                record = BudgetTarget.objects.create(month=month, amount=amount)
        except IntegrityError:
            require(False, STALE, 409)
    audit(actor, f"Budget commissions {month:%m/%Y} · {before} → {amount} XOF", record)
    return month.year


def _report(year, stamp):
    start = datetime(year, 1, 1, tzinfo=UTC)
    end = start.replace(year=year + 1)
    today = stamp.date().replace(day=1)
    targets = {
        item.month.month: item
        for item in BudgetTarget.objects.filter(
            month__gte=start.date(), month__lt=end.date()
        )
    }
    rows = (
        Settlement.objects.filter(
            checkout__in=verified(False).filter(booking__state="Terminée"),
            refund__isnull=True,
            created__gte=start,
            created__lt=end,
            created__lte=stamp,
        )
        .annotate(m=ExtractMonth("created", tzinfo=UTC))
        .values("m")
        .annotate(total=Sum("commission"), count=Count("pk"))
    )
    amounts = {row["m"]: row for row in rows}
    items = []
    for m in range(1, 13):
        target = targets.get(m)
        amount = target.amount if target else 0
        earned = amounts.get(m, {}).get("total", 0)
        day = start.date().replace(month=m)
        items.append(
            dict(
                month=day.strftime("%Y-%m"),
                amount=amount,
                version=target.version if target else 0,
                updated=target.updated if target else None,
                earned=earned,
                count=amounts.get(m, {}).get("count", 0),
                delta=(earned - amount) if amount else None,
                editable=day >= today,
            )
        )
    return dict(
        year=year,
        asOf=stamp,
        planned=sum(row["amount"] for row in items),
        earned=sum(row["earned"] for row in items),
        items=items,
    )


@transaction.atomic
def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and s.sms_verified
        and not s.owner.fixture
        and r.headers.get("X-Mobile") != "1",
        "Administration Web vérifiée requise.",
        403,
    )
    limit(f"finance-targets:{s.owner_id}", 90, 60)
    stamp = now()
    q = r.query_params
    if r.method == "POST":
        require(not q)
        year = _set_target(s.owner, d, stamp.date().replace(day=1))
    else:
        year = q.get("year", str(stamp.year))
        require(
            not d
            and set(q) <= {"year"}
            and len(q.getlist("year")) <= 1
            and re.fullmatch("20[0-9]{2}", year)
        )
        year = int(year)
    return _report(year, stamp)
