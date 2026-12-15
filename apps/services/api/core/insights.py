"""A001–A020. Indicateurs agrégés et exports du pilotage autorisé."""

from base64 import b64encode
from datetime import datetime, time, timedelta
from django.db.models import Avg, Count, Max, Q, Sum, F
from django.db.models.functions import TruncDate
from django.utils import timezone
from . import coverage, settlements
from .common import audit, limit, now, require
from .models import Account, Booking, Quote, Settlement, Subject, SearchCoverage
from .profiles import public_name
from .zones import communes
from .insights_export import export

from .reservations_admin import reservations

ROUTES = {"admin/insights": "GET", "admin/reservations": "GET"}
DAY = timedelta(days=1)
VISIBLE = Q(moderation__isnull=True) | Q(moderation__state="Rétabli")


def ratio(n, total):
    return round(100 * n / total, 1) if total else None


def parent_activity(stamp, fixture):
    """A063 A067 A068. Photographie actuelle indépendante des dates du rapport."""
    # Une seule ligne par famille même lorsque plusieurs enfants ont suivi des cours.
    done = Q(
        quote__booking__state="Terminée",
        quote__booking__closed__lte=stamp,
        quote__booking__tutor__fixture=fixture,
        quote__offer__tutor__fixture=fixture,
        quote__booking__child__owner_id=F("pk"),
    )
    parents = Account.objects.filter(
        active=True,
        fixture=fixture,
        roles__contains=["parent"],
        roles__contained_by=["parent", "teacher"],
    ).annotate(
        last_done=Max("quote__booking__closed", filter=done),
        completed=Count("quote__booking", filter=done),
    )
    counts = parents.aggregate(
        empty=Count("pk", filter=Q(completed=0)),
        recent=Count("pk", filter=Q(last_done__gte=stamp - DAY * 30)),
        occasional=Count(
            "pk",
            filter=Q(last_done__gte=stamp - DAY * 90, last_done__lt=stamp - DAY * 30),
        ),
        inactive=Count("pk", filter=Q(last_done__lt=stamp - DAY * 90)),
        once=Count("pk", filter=Q(completed=1)),
        returning=Count("pk", filter=Q(completed__range=(2, 4))),
        regular=Count("pk", filter=Q(completed__gte=5)),
    )

    def partition(*keys):
        # Le total des comptes actifs figure déjà en tête du tableau.
        # Masquer toute la ventilation si une cellule non vide est trop petite.
        if any(0 < counts[key] < coverage.THRESHOLD for key in keys):
            return None
        return {key: counts[key] for key in keys}

    return dict(
        threshold=coverage.THRESHOLD,
        hasParents=any(counts.values()),
        recency=partition("empty", "recent", "occasional", "inactive"),
        frequency=partition("empty", "once", "returning", "regular"),
    )


def period_stats(start, stop, members, bookings, fixture):
    requests = bookings.filter(created__gte=start, created__lt=stop)
    done = bookings.filter(state="Terminée", closed__gte=start, closed__lt=stop)
    quotes = Quote.objects.filter(
        parent__fixture=fixture,
        offer__tutor__fixture=fixture,
        created__gte=start,
        created__lt=stop,
    ).aggregate(total=Count("pk"), booked=Count("booking"))
    families = done.values_list("quote__parent_id", flat=True).distinct()
    previous = (
        bookings.filter(
            state="Terminée", closed__gte=start - (stop - start), closed__lt=start
        )
        .values_list("quote__parent_id", flat=True)
        .distinct()
    )
    counts = requests.aggregate(
        reserved=Count(
            "pk",
            filter=Q(
                state__in=[
                    "Confirmée",
                    "En route",
                    "Sur place",
                    "En cours",
                    "À valider",
                    "Terminée",
                ]
            ),
        ),
        cancelled=Count("pk", filter=Q(state="Annulée")),
    )
    counts.update(
        done.aggregate(
            pupils=Count("child_id", distinct=True),
            completed=Count("pk"),
            satisfaction=Avg("rating", filter=VISIBLE),
            reviews=Count("rating", filter=VISIBLE),
        )
    )
    if counts["satisfaction"] is not None:
        counts["satisfaction"] = round(counts["satisfaction"], 2)
    # Ne compter que les commissions comptabilisées sur preuve externe.
    payments = settlements.verified(fixture).filter(booking__state="Terminée")
    commissions = Settlement.objects.filter(
        created__gte=start, created__lt=stop, refund__isnull=True, checkout__in=payments
    ).aggregate(value=Sum("commission", default=0))["value"]
    counts.update(
        registrations=members.filter(created__gte=start, created__lt=stop).count(),
        conversion=ratio(quotes["booked"], quotes["total"]),
        retention=ratio(
            previous.filter(quote__parent_id__in=families).count(), previous.count()
        ),
        commissions=commissions,
    )
    return counts, done


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and set(s.owner.roles) <= {"admin", "support", "verifier"}
        and s.owner.active,
        "Administration interdite.",
        403,
    )
    params = r.query_params
    if p == "admin/reservations":
        return reservations(params, s.owner)
    fmt = params.get("export")
    require(
        set(params) <= {"start", "end", "export"}
        and all(len(params.getlist(k)) == 1 for k in params)
        and fmt in (None, "pdf", "xlsx"),
        "Filtre invalide.",
    )
    first, last = coverage.period(params)
    stamp = now()
    require(
        first.year >= 2000 and last <= timezone.localdate(stamp), "Période invalide."
    )
    limit(f"insights:{s.owner_id}", 60, 60)
    tz = timezone.get_default_timezone()
    start, stop = [
        datetime.combine(day, time.min, tzinfo=tz) for day in (first, last + DAY)
    ]
    prev = start - (stop - start)
    fixture = s.owner.fixture
    members = Account.objects.filter(fixture=fixture).filter(
        Q(roles__contains=["parent"]) | Q(roles__contains=["teacher"])
    )
    tutors = Q(active=True, approved=True, roles__contains=["teacher"])
    live = members.aggregate(
        registered=Count("pk"),
        tutors=Count("pk", filter=tutors),
        parents=Count("pk", filter=Q(active=True, roles__contains=["parent"])),
        available=Count(
            "pk",
            filter=tutors
            & Q(
                presence__expires__gt=stamp,
                presence__end__gt=stamp,
                presence__session__expires__gt=stamp,
                presence__point__isnull=False,
                presence__accuracy__gt=0,
                presence__accuracy__lte=150,
            ),
        ),
    )
    bookings = Booking.objects.filter(
        tutor__fixture=fixture, quote__parent__fixture=fixture
    )
    current, done = period_stats(start, stop, members, bookings, fixture)
    previous, _ = period_stats(prev, start, members, bookings, fixture)
    leaders = (
        done.filter(
            tutor__active=True, tutor__approved=True, tutor__roles__contains=["teacher"]
        )
        .values("tutor_id", "tutor__name")
        .annotate(count=Count("pk"), rating=Avg("rating", filter=VISIBLE))
        .order_by("-count", F("rating").desc(nulls_last=True), "tutor_id")[:10]
    )
    demand = SearchCoverage.objects.filter(
        eligible=True,
        fixture=fixture,
        day__range=(first, last),
        area__in=set(communes(fixture).values()),
        subject__in=Subject.objects.values("title"),
    )

    def top(field):
        return [
            dict(label=row[field], count=row["n"])
            for row in demand.values(field)
            .annotate(n=Sum("searches"))
            .order_by("-n", field)[:10]
        ]

    daily = dict(
        Settlement.objects.filter(
            checkout__in=settlements.verified(fixture).filter(
                booking__state="Terminée"
            ),
            refund__isnull=True,
            created__gte=start.replace(month=1, day=1),
            created__lt=stop,
        )
        .annotate(day=TruncDate("created"))
        .values("day")
        .annotate(n=Sum("commission"))
        .values_list("day", "n")
    )
    result = dict(
        fixture=fixture,
        updated=stamp.isoformat(),
        start=first.isoformat(),
        end=last.isoformat(),
        previousStart=prev.date().isoformat(),
        previousEnd=(first - DAY).isoformat(),
        live=live,
        current=current,
        previous=previous,
        revenue=dict(
            day=daily.get(last, 0),
            month=sum(
                n
                for day, n in daily.items()
                if day.replace(day=1) == last.replace(day=1)
            ),
            year=sum(n for day, n in daily.items() if day.year == last.year),
        ),
        series=[
            dict(day=str(first + i * DAY), amount=daily[first + i * DAY])
            for i in range((last - first).days + 1)
            if daily.get(first + i * DAY)
        ],
        tutors=[
            dict(
                label=public_name(row["tutor__name"]),
                count=row["count"],
                rating=round(row["rating"], 2) if row["rating"] is not None else None,
            )
            for row in leaders
        ],
        subjects=top("subject"),
        areas=top("area"),
        threshold=coverage.THRESHOLD,
    )
    if not fmt:
        result["parentActivity"] = parent_activity(stamp, fixture)
        return result
    payload = export(result, fmt)
    audit(s.owner, "Export pilotage " + fmt, s.owner)
    return dict(content=b64encode(payload).decode("ascii"), fixture=fixture)
