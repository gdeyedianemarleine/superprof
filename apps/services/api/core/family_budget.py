"""P140–149. Monthly net payments confirmed by server, Abidjan calendar."""

import re
import logging
from django.db import transaction
from datetime import UTC, datetime, timedelta
from django.db.models import OuterRef, Subquery
from .common import audit, now, one, require
from .models import Account, Booking, Event, FamilyBudget
from .settlements import verified, balance

ROUTES = {"me/budget": "GET PUT"}
PAGE = 15


def period(value):
    require(
        isinstance(value, str) and re.fullmatch(r"20[0-9]{2}-(0[1-9]|1[0-2])", value)
    )
    start = datetime.strptime(value, "%Y-%m").replace(tzinfo=UTC)
    return start, (start + timedelta(days=32)).replace(day=1)


def payments(owner, start, end):
    proof = (
        Event.objects.filter(
            resource=OuterRef("booking_id"),
            actor__isnull=True,
            recipient=owner,
            action="Confirmé par Jèko",
        )
        .order_by("created")
        .values("created")[:1]
    )
    return (
        balance(
            verified(owner.fixture).filter(
                booking__quote__parent=owner,
                booking__child__owner=owner,
                booking__state="Terminée",
            )
        )
        .annotate(confirmed=Subquery(proof))
        .filter(confirmed__gte=start, confirmed__lt=end)
        .order_by("-confirmed", "-id")
    )


def check_alert(owner, month):
    # A notification failure must not undo a confirmed payment.
    try:
        with transaction.atomic():
            _deliver_alert(owner, month)
    except Exception:
        logging.getLogger(__name__).exception("Échec de l’alerte de budget")


def _deliver_alert(owner, month):
    budget = (
        FamilyBudget.objects.select_for_update()
        .filter(owner=owner, month=month, alert=True, notified=False, amount__gt=0)
        .first()
    )
    if not budget:
        return
    start, end = period(month.strftime("%Y-%m"))
    spent = sum(
        a - b for a, b in payments(owner, start, end).values_list("amount", "refunded")
    )
    if spent >= budget.amount:
        budget.notified = True
        budget.save(update_fields=["notified"])
        audit(None, f"Budget familial atteint · {month:%m/%Y}", budget, owner)


def handle(r, p, id, s, d):
    require(
        s.role == "parent" and s.sms_verified and not s.owner.fixture,
        "Connexion parent par SMS requise.",
        403,
    )
    q = r.query_params
    require(set(q) <= {"month", "page"} and all(len(q.getlist(k)) == 1 for k in q))
    stamp = now()
    label = q.get("month", stamp.strftime("%Y-%m"))
    start, end = period(label)
    month = start.date()
    require(re.fullmatch(r"[1-9][0-9]{0,6}", q.get("page", "1")))
    parent = s.owner
    if r.method == "PUT":
        require(set(d) == {"amount", "version", "alert"} and "month" in q)
        require(type(d["amount"]) is int and 0 <= d["amount"] <= 10**9)
        require(type(d["alert"]) is bool and (d["amount"] or not d["alert"]))
        require(type(d["version"]) is int and d["version"] >= 0)
        parent = one(
            Account.objects.select_for_update(),
            pk=s.owner_id,
            active=True,
            roles__contains=["parent"],
        )
        budget = (
            FamilyBudget.objects.select_for_update()
            .filter(owner=parent, month=month)
            .first()
        )
        require(
            (budget.version if budget else 0) == d["version"],
            "Budget modifié, actualisez.",
            409,
        )
        if not budget:
            budget = FamilyBudget(owner=parent, month=month)
        else:
            budget.version += 1
        budget.amount, budget.alert = d["amount"], d["alert"]
        budget.save()
        audit(parent, "Budget mensuel modifié", budget)
        check_alert(parent, month)
    else:
        require(not d)
    budget = FamilyBudget.objects.filter(owner=parent, month=month).first()
    learners, disciplines, items = {}, {}, []
    gross = refunds = 0
    rows = payments(parent, start, end).values_list(
        "booking_id",
        "booking__child_id",
        "booking__child__nickname",
        "booking__quote__filters__subject",
        "amount",
        "refunded",
        "confirmed",
        "method",
        "disputed",
    )
    for (
        booking,
        child,
        nickname,
        subject,
        amount,
        refunded,
        date,
        method,
        disputed,
    ) in rows.iterator():
        gross += amount
        refunds += refunded
        net = amount - refunded
        learners.setdefault(child, dict(name=nickname, amount=0))["amount"] += net
        disciplines[subject] = disciplines.get(subject, 0) + net
        items.append(
            dict(
                id=booking,
                name=nickname,
                subject=subject,
                amount=amount,
                refunded=refunded,
                confirmed=date,
                method=method,
                receipt=not disputed,
            )
        )
    pages = max(1, (len(items) + PAGE - 1) // PAGE)
    page = min(int(q.get("page", "1")), pages)
    upcoming = (
        Booking.objects.filter(
            quote__parent=parent,
            child__owner=parent,
            tutor__fixture=False,
            start__gte=start,
            start__lt=end,
            state__in=["Confirmée", "En route", "Sur place", "En cours", "À valider"],
        )
        .order_by("start", "pk")
        .values_list(
            "start", "child__nickname", "quote__filters__subject", "quote__price__total"
        )
    )
    planned = 0
    agenda = []
    for date, name, subject, total in upcoming:
        planned += total
        if len(agenda) < 5:
            agenda.append(dict(start=date, name=name, subject=subject, amount=total))
    return dict(
        month=label,
        updated=stamp,
        gross=gross,
        refunded=refunds,
        net=gross - refunds,
        amount=budget.amount if budget else 0,
        version=budget.version if budget else 0,
        alert=bool(budget and budget.alert),
        notified=bool(budget and budget.notified),
        learners=list(learners.values()),
        subjects=[dict(name=k, amount=v) for k, v in disciplines.items()],
        count=len(items),
        page=page,
        pages=pages,
        items=items[(page - 1) * PAGE : page * PAGE],
        planned=planned,
        agenda=agenda,
    )
