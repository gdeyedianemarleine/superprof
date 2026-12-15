"""Surveillance agrégée des seuls encaissements rapprochés, en XOF."""

from django.core.cache import cache
from django.db.models import BigIntegerField, Count, F, Sum

from .common import limit, now, require
from .models import Refund, Settlement
from .monitoring import RENEWAL_RUN
from .refund_models import PlanRefund
from .renewal import due_policies
from .settlements import balance, verified
from .subscription_monitor import verified_payments

ROOT = "admin/finance-monitor"
ROUTES = {ROOT: "GET"}


def renewal_status():
    try:
        report = cache.get(RENEWAL_RUN)
    except Exception:
        return "cache", 0
    if report is None:
        return "missing", 0
    failures = report.get("failed") if isinstance(report, dict) else None
    if type(failures) is not int or failures < 0:
        return "cache", 0
    return ("failed" if failures else "ok"), failures


def amounts(rows, field="amount"):
    return rows.aggregate(
        count=Count("pk"), amount=Sum(field, default=0, output_field=BigIntegerField())
    )


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and s.sms_verified
        and not s.owner.fixture
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    require(not r.query_params and not d)
    limit(f"finance-monitor:{s.owner_id}", 60, 60)
    stamp = now()
    plans = verified_payments().filter(paid_at__lte=stamp)
    # Une seule lecture pour qu’un changement de statut ne puisse faire
    # compter la même demande à la fois en attente et approuvée.
    requests = {
        row["state"]: dict(count=row["n"], amount=row["total"])
        for row in PlanRefund.objects.filter(
            payment__in=plans, state__in=["pending", "approved"]
        )
        .values("state")
        .annotate(n=Count("pk"), total=Sum("amount"))
    }
    lessons = verified(False)
    # Solde comptable brut à rapprocher, jamais une autorisation de transfert.
    remaining = (
        balance(lessons.filter(booking__state="Terminée"))
        .filter(disputed=False, pending=0)
        .annotate(leftover=F("amount") - F("paid") - F("commission") - F("refunded"))
        .filter(leftover__gt=0)
    )
    confirmed = Settlement.objects.filter(
        checkout__in=lessons, refund__isnull=True
    ).aggregate(
        paid=Sum("amount", default=0),
        commission=Sum("commission", default=0),
    )
    worker, failed = renewal_status()
    return dict(
        asOf=stamp,
        worker=worker,
        failed=failed,
        due=due_policies(stamp)
        .filter(owner__fixture=False, enrollment__owner=F("owner"))
        .count(),
        activePaid=plans.filter(
            enrollment__cancelled=None, enrollment__expires__gt=stamp
        ).count(),
        planPending=requests.get("pending", dict(count=0, amount=0)),
        planApproved=requests.get("approved", dict(count=0, amount=0)),
        lessonPending=amounts(
            Refund.objects.filter(checkout__in=lessons, state="pending")
        ),
        payouts=amounts(remaining, "leftover"),
        **confirmed,
    )
