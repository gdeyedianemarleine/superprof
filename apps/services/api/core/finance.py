"""Synthèse d’administration et rapprochement des séances en francs CFA."""

import re
from datetime import date, datetime, time, timedelta

from django.db.models import (
    BigIntegerField,
    Case,
    Count,
    Exists,
    F,
    OuterRef,
    Q,
    Subquery,
    Sum,
    Value,
    When,
)
from django.db.models.functions import Cast
from django.utils import timezone

from .monitoring import signals
from .common import digest, now, require
from .models import (
    Account,
    Booking,
    Event,
    MessageModeration,
    PrivacyRequest,
    ReviewModeration,
    Ticket,
)

ROUTES = {"admin/finance": "GET"}
STATUSES = (
    "due",
    "declared",
    "confirmed",
    "jeko",
    "disputed",
    "pending",
    "review",
    "allowance",
)
PAGE_SIZE = 20
DAY = timedelta(days=1)


def filters(params):
    require(set(params) <= {"start", "end", "page", "status"}, "Filtre inconnu.")
    require(all(len(params.getlist(k)) == 1 for k in params), "Filtre en double.")
    today = timezone.localdate(now())
    try:
        last = date.fromisoformat(params.get("end", today.isoformat()))
        first = date.fromisoformat(params.get("start", (last - 29 * DAY).isoformat()))
        require(
            first <= last < date.max and last - first < 366 * DAY, "Période invalide."
        )
        require(
            all(
                params[k] == v.isoformat()
                for k, v in (("start", first), ("end", last))
                if k in params
            )
        )
    except (ValueError, OverflowError):
        require(False, "Dates attendues au format AAAA-MM-JJ.")
    page = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,8}", page), "Page invalide.")
    status = params.get("status")
    require(status is None or status in STATUSES, "Statut inconnu.")
    return first, last, int(page), status


def overview(bookings, fixture, start, stop):
    teachers = Q(roles__contains=["teacher"])
    result = Account.objects.filter(active=True, fixture=fixture).aggregate(
        parents=Count("pk", filter=Q(roles__contains=["parent"])),
        teachers=Count("pk", filter=teachers),
        approved_count=Count("pk", filter=teachers & Q(approved=True)),
        applications=Count(
            "pk",
            filter=teachers
            & Q(
                approved=False,
                reason__in=["En vérification", "Nouvelle pièce en vérification"],
            ),
        ),
    )
    result["approved"] = result.pop("approved_count")
    result.update(
        bookings.filter(created__gte=start, created__lt=stop).aggregate(
            requests=Count("pk"),
            cancelled=Count("pk", filter=Q(state="Annulée")),
            expired=Count("pk", filter=Q(state="Expirée")),
        )
    )
    result.update(
        Ticket.objects.filter(booking__in=bookings, author__fixture=fixture)
        .exclude(state="Clôturé")
        .aggregate(
            open_tickets=Count("pk"),
            unassigned=Count("pk", filter=Q(agent__isnull=True)),
        )
    )
    result["privacy"] = PrivacyRequest.objects.filter(
        owner__fixture=fixture, state__in=["Reçue", "En cours"]
    ).count()
    active = ("Signalé", "Réexamen")
    result["moderation"] = (
        ReviewModeration.objects.filter(booking__in=bookings, state__in=active).count()
        + MessageModeration.objects.filter(
            message__booking__in=bookings,
            message__sender__fixture=fixture,
            state__in=active,
        ).count()
    )
    return result


def classified(bookings, fixture):
    # Une mise en sécurité peut remplacer l’état et la date de clôture d’un cours
    # déjà terminé. Conserver alors la date du bilan validé dans le journal.
    finished = Event.objects.filter(
        resource=OuterRef("pk"), action="finish", actor_id=OuterRef("quote__parent_id")
    ).order_by("created")
    disputes = Ticket.objects.filter(
        booking_id=OuterRef("pk"), author__fixture=fixture
    ).exclude(state="Clôturé")
    normal = Q(checkout__isnull=True) | Q(checkout__state__in=["error", "cancelled"])
    return (
        bookings.annotate(
            finished=Case(
                When(state="Terminée", then=F("closed")),
                default=Subquery(finished.values("created")[:1]),
            )
        )
        .annotate(amount=Cast("quote__price__total", BigIntegerField()))
        .annotate(
            status=Case(
                When(Exists(disputes) | Q(state="En revue"), then=Value("disputed")),
                When(state="Clôturée par assistance", then=Value("review")),
                When(
                    payment="Confirmé par Jèko",
                    checkout__state="success",
                    checkout__request_id__isnull=False,
                    checkout__amount=F("amount"),
                    then=Value("jeko"),
                ),
                When(
                    payment="",
                    checkout__state__in=["queued", "creating", "pending"],
                    checkout__amount=F("amount"),
                    then=Value("pending"),
                ),
                When(
                    normal & Q(payment="Réception confirmée"), then=Value("confirmed")
                ),
                When(
                    payment="Couvert par abonnement",
                    allowanceuse__isnull=False,
                    checkout__isnull=True,
                    then=Value("allowance"),
                ),
                When(normal & Q(payment="Déclaré payé"), then=Value("declared")),
                When(normal & Q(payment=""), then=Value("due")),
                default=Value("review"),
            )
        )
    )


def ledger(bookings, fixture, start, stop):
    return classified(bookings, fixture).filter(
        state__in=["Terminée", "En revue", "Clôturée par assistance"],
        finished__gte=start,
        finished__lt=stop,
    )


def handle(r, p, id, s, d):
    require(s.role == "admin", "Rôle interdit.", 403)
    first, last, page, status = filters(r.query_params)
    tz = timezone.get_default_timezone()
    start, stop = (
        datetime.combine(day, time.min, tzinfo=tz) for day in (first, last + DAY)
    )
    fixture = s.owner.fixture
    bookings = Booking.objects.filter(
        quote__parent__fixture=fixture, tutor__fixture=fixture
    )
    metrics = overview(bookings, fixture, start, stop)
    rows = ledger(bookings, fixture, start, stop)
    totals = {key: dict(count=0, amount=0) for key in STATUSES}
    for group in rows.values("status").annotate(n=Count("pk"), gross=Sum("amount")):
        totals[group["status"]] = dict(count=group["n"], amount=group["gross"])
    metrics["completed"] = sum(v["count"] for v in totals.values())
    count = metrics["completed"]
    if status:
        rows = rows.filter(status=status)
        count = totals[status]["count"]
    offset = (page - 1) * PAGE_SIZE
    items = [
        dict(
            ref=digest("finance:" + str(pk))[:16],
            date=timezone.localdate(end).isoformat(),
            amount=amount,
            status=kind,
        )
        for pk, end, amount, kind in rows.order_by("-finished", "-pk").values_list(
            "pk", "finished", "amount", "status"
        )[offset : offset + PAGE_SIZE]
    ]
    return dict(
        start=first.isoformat(),
        end=last.isoformat(),
        fixture=fixture,
        currency="XOF",
        overview=metrics,
        alerts=signals(fixture),
        totals=totals,
        page=page,
        pages=max(1, (count + PAGE_SIZE - 1) // PAGE_SIZE),
        count=count,
        items=items,
    )
