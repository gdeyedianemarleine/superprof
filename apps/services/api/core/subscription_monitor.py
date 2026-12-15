"""Registre administratif, revenu confirmé et reprise après perte de réponse."""

from datetime import timedelta
import re
from uuid import UUID
from django.db import transaction
from django.db.models import Count, Exists, F, OuterRef, Q, Sum
from . import jeko
from .common import audit, limit, one, now, require
from .models import Account, Enrollment, Event, PlanPayment
from .paid_plans import advance

ROOT = "admin/subscriptions"
ROUTES = {ROOT: "GET", ROOT + "/<uuid:id>/verify": "POST"}


def verified_payments():
    evidence = Event.objects.filter(
        resource=OuterRef("enrollment_id"),
        actor__isnull=True,
        recipient_id=OuterRef("enrollment__owner_id"),
        action="Abonnement confirmé par Jèko",
    )
    return PlanPayment.objects.filter(
        Exists(evidence),
        state="paid",
        paid_at__isnull=False,
        request_id__isnull=False,
        method__in=jeko.METHODS,
        amount__gt=0,
        amount=F("enrollment__quote"),
        enrollment__mode="paid",
        enrollment__owner__fixture=False,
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
    stamp = now()
    rows = PlanPayment.objects.filter(enrollment__owner__fixture=False)
    if p == ROOT:
        limit(f"subscriptions:{s.owner_id}", 90, 60)
        q = r.query_params
        require(
            not d
            and set(q) <= {"page"}
            and len(q.getlist("page")) <= 1
            and re.fullmatch("[1-9][0-9]{0,5}", q.get("page", "1"))
        )
        page = int(q.get("page", "1"))
        active = Q(enrollment__expires__gt=stamp, enrollment__cancelled=None)
        stats = verified_payments().aggregate(
            active=Count("pk", filter=active),
            expiring=Count(
                "pk",
                filter=active & Q(enrollment__expires__lte=stamp + timedelta(days=7)),
            ),
            revenue=Sum(
                "amount",
                filter=Q(paid_at__gte=stamp - timedelta(days=30), paid_at__lte=stamp),
                default=0,
            ),
        )
        orders = rows.filter(state__in=["pending", "review"]).order_by(
            "-created", "-pk"
        )
        stats.update(
            orders.aggregate(
                pending=Count("pk", filter=Q(state="pending")),
                review=Count("pk", filter=Q(state="review")),
            )
        )
        offset = (page - 1) * 20
        orders = list(orders[offset : offset + 21])
        return dict(
            stats=stats,
            page=page,
            more=len(orders) > 20,
            updated=stamp,
            items=[
                dict(
                    id=row.pk,
                    reference="plan-" + row.pk.hex,
                    status=row.state,
                    amount=row.amount,
                    method=row.method,
                    created=row.created,
                    missing=row.request_id is None,
                )
                for row in orders[:20]
            ],
        )
    limit(f"verify-plan:{s.owner_id}", 20, 60)
    require(not r.query_params and set(d) <= {"requestId"})
    require(jeko.configured(), "Passerelle indisponible.", 503)
    initial = one(rows.select_related("enrollment"), pk=id)
    user = one(
        Account.objects.select_for_update(),
        pk=initial.enrollment.owner_id,
        fixture=False,
        active=True,
    )
    enrollment = one(
        Enrollment.objects.select_for_update(),
        pk=initial.enrollment_id,
        owner=user,
        mode="quote",
        cancelled=None,
    )
    row = one(PlanPayment.objects.select_for_update(), pk=id, enrollment=enrollment)
    require(
        row.state in ("pending", "review")
        and row.next_check <= stamp
        and row.created <= stamp - timedelta(seconds=60),
        "Veuillez patienter avant une nouvelle vérification.",
        409,
    )
    if row.request_id is None:
        require(row.state == "review" and isinstance(d.get("requestId"), str))
        # Jamais enregistré avant la vérification distante de la référence,
        # de la boutique, du moyen et du montant par le client Jèko.
        row.request_id = UUID(d["requestId"])
        require(
            not PlanPayment.objects.filter(request_id=row.request_id).exists(),
            "Référence indisponible.",
            409,
        )
    else:
        require(not d)
    row.next_check = stamp + timedelta(seconds=60)
    row.save(update_fields=["next_check"])
    audit(s.owner, "Vérification administrative de formule", row)
    result = dict(status=row.state, verified=False)

    def verify():
        response = {}
        advance(row, user.pk, response)
        if response:
            result.update(status=response["status"], verified=True)

    transaction.on_commit(verify)
    return result
