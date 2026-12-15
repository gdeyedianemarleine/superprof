"""Suggestions indicatives sur sept dates locales, sans publier l'agenda brut."""

from datetime import UTC, datetime, time, timedelta
from uuid import UUID
from zoneinfo import ZoneInfo

from .common import date, limit, mins, now, one, require
from .geo import available, candidates
from .models import Account, Allocation

ROUTES = {"searches/<uuid:id>/slots": "GET"}
ZONE = ZoneInfo("Africa/Abidjan")
DAYS = 7
MAX_PER_DAY = 3
MARGIN = mins(10)


def suggest(tutor, duration, instant):
    first = instant.astimezone(ZONE).date()
    midnight = datetime.combine(first, time.min, tzinfo=ZONE)
    length = mins(duration)
    # Une seule lecture des engagements pour toute la semaine. Les plages
    # réservées en base incluent déjà les marges de la séance existante.
    busy = list(
        Allocation.objects.filter(
            tutor=tutor,
            reserved__overlap=(
                instant,
                midnight + timedelta(days=DAYS) + length + MARGIN,
            ),
        ).values_list("reserved", flat=True)
    )
    slots = []
    for offset in range(DAYS):
        day = midnight + timedelta(days=offset)
        valid = []
        for minute in range(0, 1440, 15):
            start = day + mins(minute)
            end = start + length
            if start < instant + mins(45) or not available(tutor, start, end, None):
                continue
            if any(
                period.lower < end + MARGIN and start - MARGIN < period.upper
                for period in busy
            ):
                continue
            valid.append(start)
        # Répartir les choix entre matin, après-midi et fin de journée.
        # Une plage déclarée hors de ces horaires peut aussi être retenue.
        chosen = []
        for hour in (9, 14, 17):
            if not valid:
                break
            target = day + timedelta(hours=hour)
            selected = min(valid, key=lambda value: abs(value - target))
            chosen.append(selected)
            valid = [v for v in valid if abs(v - selected) >= length]
        slots.extend(sorted(chosen)[:MAX_PER_DAY])
    return [value.astimezone(UTC).isoformat() for value in slots]


def handle(r, route, identifier, s, data):
    require(s.role == "parent", "Rôle interdit.", 403)
    require(
        set(r.query_params) == {"offer"} and len(r.query_params.getlist("offer")) == 1,
        "Choisissez une seule offre.",
    )
    offer = str(UUID(r.query_params["offer"]))
    limit("slots:" + str(s.owner_id), 60, 600)
    search = one(
        s.search_set.select_related("home"), pk=identifier, home__owner=s.owner
    )
    instant = now()
    require(
        search.expires > instant and not search.home.archived, "Recherche expirée.", 410
    )
    filters = search.filters
    start = date(filters["start"]) if filters.get("start") else instant + mins(45)
    # Réappliquer le classement entier avant d'identifier l'offre, afin
    # qu'une offre hors des 20 résultats ne rende pas son agenda accessible.
    results = candidates(s.owner, search.home, filters, start, instant, page_size=20)
    selected = next((item for item in results if item["id"] == offer), None)
    require(selected is not None, "Offre indisponible.", 404)
    tutor = one(
        Account.objects.only("calendar"),
        pk=selected["tutor"],
        active=True,
        approved=True,
    )
    return dict(
        offer=offer,
        timezone=ZONE.key,
        duration=filters["duration"],
        total=selected["price"]["total"],
        slots=suggest(tutor, filters["duration"], instant),
    )
