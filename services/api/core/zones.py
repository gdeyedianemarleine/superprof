"""Secteurs publics de desserte. Aucun point de domicile ne sert de centre."""

import re
from functools import lru_cache
from collections import Counter
from django.conf import settings
from .common import audit, limit, one, require
from .models import ServiceZone
from .public_text import clean_public
from .gazetteer import catalog, normalize as key


def centers(fixture):
    result = dict(settings.CITY.centers)
    for label, lon, lat in (
        ServiceZone.objects.filter(fixture=fixture, active=True)
        .order_by("label")
        .values_list("label", "lon", "lat")
    ):
        result[label] = (lon, lat)
    return result


def communes(fixture):
    return settings.CITY.communes | dict(
        ServiceZone.objects.filter(fixture=fixture).values_list("label", "locality")
    )


@lru_cache(maxsize=1)
def homonyms():
    names = Counter(term for term, _ in catalog()[2])
    return {name for name, n in names.items() if n > 1}


def label_part(text):
    if text == "":
        return ""
    part = clean_public(text, 32)
    require(
        re.fullmatch(r"[^\W\d_][\w ’'.-]*", part) and "_" not in part,
        "Nom de secteur invalide.",
    )
    return part


FIELDS = ("id", "label", "version", "active", "place")


def handle(r, identifier, actor, data):
    rows = ServiceZone.objects.filter(fixture=actor.fixture)
    if r.method == "GET":
        return list(rows.order_by("label").values(*FIELDS))
    limit("zone" + str(actor.pk), 60, 600)
    if identifier:
        require(
            set(data) == {"version", "active"}
            and type(data["version"]) is int
            and type(data["active"]) is bool
        )
        zone = one(rows.select_for_update(), pk=identifier)
        require(
            zone.version == data["version"], "Secteur déjà modifié. Actualisez.", 409
        )
        if zone.active != data["active"]:
            zone.active = data["active"]
            zone.version += 1
            zone.save(update_fields=["active", "version"])
            audit(actor, "Secteur actif" if zone.active else "Secteur suspendu", zone)
    else:
        require(
            set(data) == {"place", "district", "sector"} and type(data["place"]) is int
        )
        place = catalog()[0].get(data["place"])
        require(place, "Lieu inconnu.")
        district, sector = label_part(data["district"]), label_part(data["sector"])
        require(not sector or district, "Indiquez le quartier avant le sous-quartier.")
        locality = place["name"]
        if key(locality) in homonyms():
            locality += f" ({place['region']} · {'OSM' if place['id']<0 else 'GN'}{abs(place['id'])})"
        label = " · ".join(filter(None, [locality, district, sector]))
        slug = key(label)
        require(
            len(label) <= 100
            and slug
            and slug not in {key(x) for x in settings.CITY.centers},
            "Nom déjà utilisé ou trop long.",
        )
        zone, created = ServiceZone.objects.get_or_create(
            fixture=actor.fixture,
            key=slug,
            defaults=dict(
                place=place["id"],
                label=label,
                locality=locality,
                lat=place["lat"],
                lon=place["lon"],
            ),
        )
        require(created, "Secteur déjà enregistré.", 409)
        audit(actor, "Secteur créé", zone)
    return {k: getattr(zone, k) for k in FIELDS}
