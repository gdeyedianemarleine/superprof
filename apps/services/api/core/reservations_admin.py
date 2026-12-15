"""Agenda de supervision. Lecture seule, sans coordonnées, identité ni contenu privé."""

import re
from collections import defaultdict
from datetime import datetime, time, timedelta

from django.db.models import Count, Exists, OuterRef, Q, Sum
from django.utils import timezone

from . import coverage
from .common import limit, now, require
from .models import Booking, Event, Subject, Ticket
from .public_text import display_public, has_contact
from .weekly import WEEKLY_CREATED

PAGE = 20
STATES = [
    "En attente",
    "Contre-proposition",
    "Confirmée",
    "En route",
    "Sur place",
    "En cours",
    "À valider",
    "Terminée",
    "En revue",
    "Annulée",
    "Refusée",
    "Expirée",
]
# Ne jamais restituer les événements bruts (raison libre, identifiant, message).
HISTORY = {
    "En attente": "Demande reçue",
    "accept": "Confirmation",
    "counter": "Contre-proposition",
    "cancel": "Annulation",
    "refuse · Indisponible": "Refus",
    "refuse · Trajet impossible": "Refus",
    "depart": "Départ",
    "arrive": "Arrivée",
    "start": "Début du cours",
    "delay": "Retard annoncé",
    "report": "Bilan transmis",
    "finish": "Fin validée",
    "absence": "Absence signalée",
    "absence_reply": "Réponse à une absence",
    "dispute": "Contestation",
    "online_request": "Demande du parent pour un cours en ligne",
    "online_reply": "Réponse à la demande en ligne",
    "online_withdraw": "Demande en ligne retirée",
    **{
        f"Report {verb}": f"Report {verb}"
        for verb in ("proposé", "accepté", "refusé", "retiré")
    },
}


def reservations(params, actor):
    require(
        set(params) <= {"start", "end", "state", "flag", "subject", "page"}
        and all(len(params.getlist(k)) == 1 for k in params),
        "Filtre invalide.",
    )
    limit(f"reservations:{actor.pk}", 90, 60)
    today = timezone.localdate(now())
    if "end" not in params and "start" not in params:
        first, last = today - timedelta(days=7), today + timedelta(days=22)
    else:
        first, last = coverage.period(params)
    require(first.year >= 2000 and last.year < 9999, "Période invalide.")
    page = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,7}", page), "Page invalide.")
    page = int(page)
    tz = timezone.get_default_timezone()
    start = datetime.combine(first, time.min, tzinfo=tz)
    stop = datetime.combine(last + timedelta(days=1), time.min, tzinfo=tz)
    tickets = Ticket.objects.filter(booking_id=OuterRef("pk"))
    events = Event.objects.filter(resource=OuterRef("pk"))
    weekly = Q(
        Exists(
            events.filter(action=WEEKLY_CREATED, actor_id=OuterRef("quote__parent_id"))
        )
    )
    extended = Q(lessonextension__state="accepted")
    flags = {
        "absence": Exists(tickets.filter(kind="absence")),
        "dispute": Exists(tickets.exclude(state="Clôturé")),
        "delay": Exists(events.filter(action="delay")),
        "rescheduled": Exists(events.filter(action="Report accepté")),
        "pending": ~Q(reschedule={}),
        "online": Q(online_request__in=["requested", "interested"]),
        "report": ~Q(report={}),
        "package": Q(packageuse__restored__isnull=True, packageuse__isnull=False),
        "weekly": weekly,
        "extension": Q(lessonextension__isnull=False),
        "extended": extended,
    }
    qs = Booking.objects.filter(
        start__gte=start,
        start__lt=stop,
        tutor__fixture=actor.fixture,
        quote__parent__fixture=actor.fixture,
        quote__offer__tutor__fixture=actor.fixture,
    )
    subjects = [
        name
        for name in Subject.objects.order_by("title").values_list("title", flat=True)
        if name and not has_contact(name)
    ]
    if "subject" in params:
        require(params["subject"] in subjects, "Matière inconnue.")
        qs = qs.filter(quote__offer__subject__title=params["subject"])
    if "state" in params:
        require(params["state"] in STATES, "État inconnu.")
        qs = qs.filter(state=params["state"])
    if "flag" in params:
        require(params["flag"] in flags, "Suivi inconnu.")
        qs = qs.filter(flags[params["flag"]])
    stats = qs.aggregate(
        total=Count("pk"),
        pending=Count("pk", filter=Q(state__in=["En attente", "Contre-proposition"])),
        confirmed=Count("pk", filter=Q(state="Confirmée")),
        finished=Count("pk", filter=Q(state="Terminée")),
        cancelled=Count("pk", filter=Q(state="Annulée")),
        weekly=Count("pk", filter=weekly),
        weeklyConfirmed=Count("pk", filter=weekly & Q(state="Confirmée")),
        weeklyFinished=Count("pk", filter=weekly & Q(state="Terminée")),
        weeklyCancelled=Count("pk", filter=weekly & Q(state="Annulée")),
        extensionLessons=Count("lessonextension"),
        extensionPending=Count("pk", filter=Q(lessonextension__state="pending")),
        extensionAccepted=Count("pk", filter=extended),
        extensionMinutes=Sum("lessonextension__minutes", filter=extended, default=0),
    )
    pages = max(1, (stats["total"] + PAGE - 1) // PAGE)
    page = min(page, pages)
    items = list(
        qs.annotate(
            absence=flags["absence"],
            dispute=flags["dispute"],
            delay=flags["delay"],
        )
        .order_by("start", "pk")
        .values(
            "pk",
            "created",
            "start",
            "state",
            "quote__parent_id",
            "tutor_id",
            "quote__offer__subject__title",
            "quote__offer__grade",
            "quote__price__duration",
            "report",
            "absence",
            "dispute",
            "delay",
            "online_request",
            "reschedule",
            "closed",
        )[(page - 1) * PAGE : page * PAGE]
    )
    owners = {row["pk"]: (row["quote__parent_id"], row["tutor_id"]) for row in items}
    history = defaultdict(list)
    for key, account, action, stamp in (
        Event.objects.filter(
            resource__in=owners.keys(),
            action__in=HISTORY.keys(),
        )
        .order_by("created", "pk")
        .values_list("resource", "actor_id", "action", "created")
    ):
        parent, teacher = owners[key]
        role = (
            "Parent"
            if account == parent
            else "Répétiteur" if account == teacher else "Service"
        )
        history[key].append(
            dict(action=HISTORY[action], role=role, date=stamp.isoformat())
        )
    return dict(
        fixture=actor.fixture,
        stats=stats,
        start=str(first),
        end=str(last),
        subjects=subjects,
        states=STATES,
        pages=pages,
        page=page,
        items=[
            dict(
                start=row["start"].isoformat(),
                requested=row["created"].isoformat(),
                state=row["state"] if row["state"] in STATES else "Autre",
                subject=display_public(row["quote__offer__subject__title"]),
                grade=display_public(row["quote__offer__grade"]),
                duration=row["quote__price__duration"],
                report=bool(row["report"]),
                delay=row["delay"],
                absence=row["absence"],
                dispute=row["dispute"],
                pending=bool(row["reschedule"]),
                online=row["online_request"] in {"requested", "interested"},
                history=history[row["pk"]],
                closed=row["closed"].isoformat() if row["closed"] else None,
            )
            for row in items
        ],
    )
