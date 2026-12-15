"""Carte nationale agrégée. Seuls des centres publics du catalogue sont projetés."""

from collections import defaultdict
from datetime import timedelta
from decimal import Decimal
from functools import lru_cache

from django.conf import settings
from django.db.models import (
    Avg,
    Case,
    CharField,
    DecimalField,
    F,
    OuterRef,
    Q,
    Subquery,
    Sum,
    Value,
    When,
)
from django.utils import timezone

from .common import limit, now, require
from .coverage import THRESHOLD
from .coverage_models import SearchCoverage
from .gazetteer import catalog
from .models import Offer, ServiceZone
from .public_text import has_contact

ROOT = "admin/coverage-map"
ROUTES = {ROOT: "GET"}


@lru_cache(maxsize=1)
def backdrop():
    # Une case représente environ 11 km. Jamais de point d'un terminal.
    return sorted(
        {(round(p["lon"] * 10), round(p["lat"] * 10)) for p in catalog()[0].values()}
    )


def centers():
    # Un seul centre par localité. Les quartiers reprennent le centre public
    # de la localité même lorsque l'administrateur a activé plusieurs secteurs.
    result = {}
    for label, area in settings.CITY.communes.items():
        result.setdefault(area, settings.CITY.centers[label])
    for area, place in (
        ServiceZone.objects.filter(fixture=False, active=True)
        .order_by("locality", "place")
        .values_list("locality", "place")
    ):
        public = catalog()[0].get(place)
        if public and not has_contact(area):
            result.setdefault(area, (public["lon"], public["lat"]))
    return result


def supply():
    localities = ServiceZone.objects.filter(
        fixture=False, active=True, label=OuterRef("area")
    ).values("locality")[:1]
    rows = (
        Offer.objects.filter(
            active=True,
            subject__active=True,
            tutor__approved=True,
            tutor__active=True,
            tutor__fixture=False,
            tutor__roles__contains=["teacher"],
        )
        .annotate(
            commune=Case(
                *(
                    When(area=label, then=Value(name))
                    for label, name in settings.CITY.communes.items()
                ),
                default=Subquery(localities),
                output_field=CharField(),
            )
        )
        # Chaque répétiteur ne pèse qu'une fois dans chaque moyenne locale,
        # quel que soit le nombre de niveaux, matières ou quartiers proposés.
        .values("commune", "tutor_id")
        .annotate(
            radius_mean=Avg(
                "radius",
                filter=Q(radius__gt=0, radius__lte=10000),
                output_field=DecimalField(),
            ),
            travel_mean=Avg(
                "travel",
                filter=Q(travel__range=(0, 100000)),
                output_field=DecimalField(),
            ),
        )
    )
    # Exclusion indépendante des valeurs manquantes ou hors bornes.
    # Des frais nuls sont bien une donnée, un rayon nul ne l'est pas.
    measurements = (
        ("radius_mean", "radiusMeters", 1000, 10000),
        ("travel_mean", "travelXof", 500, 100000),
    )
    totals = defaultdict(lambda: defaultdict(int))
    for row in rows.iterator(chunk_size=1000):
        if not row["commune"]:
            continue
        group = totals[row["commune"]]
        group["teachers"] += 1
        for field, key, _, _ in measurements:
            if row[field] is not None:
                group[field] += row[field]
                group[key] += 1
    result = {}
    for commune, group in totals.items():
        if group["teachers"] < THRESHOLD:
            continue
        # Ne renvoyer que les bornes basses de tranches, jamais les comptes
        # exacts, les identifiants ou les moyennes de chaque enseignant.
        item = dict(supply=max(n for n in (5, 10, 20, 50) if n <= group["teachers"]))
        for field, key, step, ceiling in measurements:
            item[key] = None
            if group[key] >= THRESHOLD:
                mean = group[field] / Decimal(group[key])
                # La dernière tranche inclut le plafond pour ne pas isoler sa valeur.
                item[key] = min(int(mean // step) * step, ceiling - step)
        result[commune] = item
    return result


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and not s.owner.fixture
        and s.sms_verified
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    params = r.query_params
    days = params.get("days", "30")
    require(
        not d
        and set(params) <= {"days"}
        and len(params.getlist("days")) <= 1
        and days in ("7", "30", "90"),
        "Période invalide.",
    )
    limit(f"coverage-map:{s.owner_id}", 45, 60)
    stamp = now()
    end = timezone.localdate(stamp)
    start = end - timedelta(days=int(days) - 1)
    # Seuil journalier de parents distincts vérifié lors de la collecte,
    # avant toute agrégation ou sélection d'une période.
    demand = {
        row["area"]: row
        for row in SearchCoverage.objects.filter(
            eligible=True,
            day__range=(start, end),
            fixture=False,
            searches__gte=THRESHOLD,
            empty__lte=F("searches"),
        )
        .values("area")
        .annotate(total=Sum("searches"), empty=Sum("empty"))
    }
    available = supply()
    items = []
    for area, (lon, lat) in centers().items():
        volume = demand.get(area)
        if not volume and area not in available:
            continue
        offer = available.get(area, {})
        items.append(
            dict(
                area=area,
                lon=round(lon, 2),
                lat=round(lat, 2),
                supply=offer.get("supply"),
                radiusMeters=offer.get("radiusMeters"),
                travelXof=offer.get("travelXof"),
                demand=volume["total"] if volume else None,
                empty=volume["empty"] if volume else None,
            )
        )
    # À volume manquant égal et positif, le plus petit dénominateur donne
    # le taux le plus élevé. Le classement précède tout arrondi d'affichage.
    items.sort(
        key=lambda row: (
            row["demand"] is None,
            -(row["empty"] or 0),
            row["demand"] if row["empty"] else 0,
            row["area"],
        )
    )
    previous = None
    rank = None
    for index, item in enumerate(items, 1):
        missing, total = item["empty"], item["demand"]
        item["emptyRateBp"] = (10000 * missing + total // 2) // total if total else None
        item["priority"] = None
        if missing:
            if previous != (missing, total):
                rank = index
                previous = (missing, total)
            item["priority"] = rank
    return dict(
        start=start,
        end=end,
        asOf=stamp,
        threshold=THRESHOLD,
        grid=backdrop(),
        items=items,
    )
