"""Revue des demandes Jèko, sans appel marchand ni écriture comptable."""

import re
from datetime import timedelta
from django.db.models import Exists, OuterRef
from .common import audit, digest, now, require
from .jeko import METHODS
from .models import Checkout
from .settlements import balance, verified

ROUTES = {"admin/payment-review": "GET"}
STATES = ("paid", "pending", "failed", "review", "cancelled")


def classify(row):
    allocated = row.refunded + row.paid + row.commission + row.pending
    if row.checked:
        if allocated > row.amount:
            return "review", "Solde négatif"
        return "paid", ""
    if (
        allocated
        or row.state == "success"
        or row.booking.payment == "Confirmé par Jèko"
    ):
        return "review", "Preuves ou montants incohérents"
    if row.state in ("queued", "creating", "pending"):
        return "pending", ""
    if row.state == "error":
        return "failed", ""
    if row.state == "cancelled":
        return "cancelled", ""
    return "review", "Confirmation à contrôler"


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
    q = r.query_params
    require(
        not d
        and set(q) <= {"page", "days", "status"}
        and all(len(q.getlist(k)) == 1 for k in q)
    )
    raw = q.get("page", "1")
    days = q.get("days", "30")
    status = q.get("status", "all")
    require(
        re.fullmatch("[1-9][0-9]{0,5}", raw)
        and days in ("7", "30", "90")
        and status in ("all", *STATES)
    )
    page = int(raw)
    stamp = now()
    rows = Checkout.objects.filter(
        created__gte=stamp - timedelta(days=int(days)),
        created__lte=stamp,
        booking__tutor__fixture=False,
        booking__quote__parent__fixture=False,
    )
    rows = (
        balance(rows)
        .annotate(checked=Exists(verified(False).filter(pk=OuterRef("pk"))))
        .select_related("booking")
        .only("amount", "created", "state", "method", "booking__payment")
        .order_by("-created", "-pk")
    )
    totals = dict.fromkeys(STATES, 0)
    totals.update(gross=0, commission=0, transferred=0, refunded=0)
    items = []
    matched = 0
    # Un seul instantané SQL pour les compteurs et la page, sans conserver le registre en mémoire.
    for row in rows.iterator(chunk_size=500):
        state, reason = classify(row)
        totals[state] += 1
        if state == "paid":
            totals["gross"] += row.amount
            totals["commission"] += row.commission
            totals["transferred"] += row.paid
            totals["refunded"] += row.refunded
        if status not in ("all", state):
            continue
        matched += 1
        if (page - 1) * 20 < matched <= page * 20:
            items.append(
                dict(
                    reference=digest("reconciliation/" + str(row.pk))[:14],
                    created=row.created,
                    amount=row.amount,
                    method=row.method if row.method in METHODS else "—",
                    status=state,
                    reason=reason,
                )
            )
    audit(s.owner, "Consultation du rapprochement Jèko", s.owner)
    return dict(
        days=int(days),
        page=page,
        more=matched > page * 20,
        totals=totals,
        items=items,
        updated=stamp,
    )
