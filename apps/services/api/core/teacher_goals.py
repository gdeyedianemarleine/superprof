"""Bilan mensuel strictement personnel. Aucun score de classement ou sanction."""

from datetime import timedelta
from django.db import transaction
from django.db.models import Count, Exists, F, OuterRef, Q, Sum
from .common import audit, limit, now, one, require
from .family_budget import period
from .goal_models import TeacherGoal
from .lessons import DONE
from .models import Account, Booking, Event, Settlement
from .settlements import verified

ROOT = "me/teacher-goals"
ROUTES = {ROOT: "GET POST"}
MAX = 1_000_000_000


def _pair(value, total):
    return dict(value=value, total=total)


def _activity(owner, start, end, stamp):
    scope = Booking.objects.filter(
        tutor=owner,
        quote__parent__fixture=False,
        child__owner_id=F("quote__parent_id"),
        quote__offer__tutor=owner,
    )
    own = Event.objects.filter(resource=OuterRef("pk"), actor=owner, created__lte=stamp)
    accepted = Event.objects.filter(
        resource=OuterRef("pk"), action="accept", created__lte=stamp
    ).filter(Q(actor=owner) | Q(actor=OuterRef("quote__parent_id")))
    # On ne déduit pas la présence d’un simple statut. Le départ de la séance
    # est attesté par l’événement start après validation du code du parent.
    due = (
        scope.filter(
            Exists(accepted), start__gte=start, start__lt=end, start__lte=stamp
        )
        .exclude(cancelled_by="parent")
        .annotate(
            arrived=Exists(own.filter(action="arrive")),
            punctual=Exists(
                own.filter(action="arrive", created__lte=OuterRef("start"))
            ),
            started=Exists(own.filter(action="start")),
        )
        .aggregate(
            expected=Count("pk"),
            arrived_count=Count("pk", filter=Q(arrived=True)),
            punctual_count=Count("pk", filter=Q(punctual=True)),
            started_count=Count("pk", filter=Q(started=True)),
        )
    )
    answered = own.filter(
        Q(action__in=["accept", "counter"]) | Q(action__startswith="refuse · ")
    )
    requests = (
        scope.filter(created__gte=start, created__lt=end, created__lte=stamp)
        .annotate(replied=Exists(answered))
        .filter(Q(replied=True) | (Q(deadline__lte=stamp) & ~Q(cancelled_by="parent")))
        .aggregate(count=Count("pk"), replies=Count("pk", filter=Q(replied=True)))
    )
    previous = (start - timedelta(days=1)).replace(day=1)
    families = scope.filter(state=DONE, closed__lte=stamp)
    current = families.filter(closed__gte=start, closed__lt=end)
    last = families.filter(closed__gte=previous, closed__lt=start)
    return dict(
        attendance=_pair(due["started_count"], due["expected"]),
        punctuality=_pair(due["punctual_count"], due["arrived_count"]),
        response=_pair(requests["replies"], requests["count"]),
        retention=_pair(
            last.filter(quote__parent_id__in=current.values("quote__parent_id"))
            .values("quote__parent_id")
            .distinct()
            .count(),
            last.values("quote__parent_id").distinct().count(),
        ),
    )


def _update(owner, month, d):
    require(set(d) == {"month", "goal", "costs", "version"})
    require(type(d["version"]) is int and d["version"] >= 0)
    require(
        all(type(d[key]) is int and 0 <= d[key] <= MAX for key in ("goal", "costs"))
    )
    actor = one(
        Account.objects.select_for_update(),
        pk=owner.pk,
        fixture=False,
        active=True,
        roles__contains=["teacher"],
    )
    row = TeacherGoal.objects.filter(owner=actor, month=month).first()
    require(
        (row.version if row else 0) == d["version"],
        "Bilan déjà modifié. Actualisez avant de recommencer.",
        409,
    )
    if row is None:
        row = TeacherGoal(owner=actor, month=month)
    elif row.goal == d["goal"] and row.costs == d["costs"]:
        return row
    else:
        row.version += 1
    row.goal = d["goal"]
    row.costs = d["costs"]
    row.save()
    audit(actor, "Mise à jour du bilan personnel", row)
    return row


@transaction.atomic
def handle(r, p, id, s, d):
    require(
        s.role == "teacher" and s.sms_verified and not s.owner.fixture,
        "Accès réservé au répétiteur vérifié par téléphone.",
        403,
    )
    limit(f"teacher-goals:{s.owner_id}", 90, 60)
    stamp = now()
    params = r.query_params
    if r.method == "POST":
        require(not params)
        label = d["month"]
    else:
        require(
            not d and set(params) <= {"month"} and len(params.getlist("month")) <= 1
        )
        label = params.get("month", stamp.strftime("%Y-%m"))
    start, end = period(label)
    if r.method == "POST":
        row = _update(s.owner, start.date(), d)
    else:
        row = TeacherGoal.objects.filter(owner=s.owner, month=start.date()).first()
    net = Settlement.objects.filter(
        checkout__in=verified(False).filter(booking__tutor=s.owner),
        refund__isnull=True,
        created__gte=start,
        created__lt=end,
        created__lte=stamp,
    ).aggregate(paid=Sum("amount", default=0), commission=Sum("commission", default=0))
    costs = row.costs if row else 0
    return dict(
        month=label,
        version=row.version if row else 0,
        goal=row.goal if row else 0,
        costs=costs,
        result=net["paid"] - costs,
        **net,
        **_activity(s.owner, start, end, stamp),
    )
