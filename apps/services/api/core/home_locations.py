"""E117 à E119. Les seuls points renvoyés sont les centres de secteurs publics."""

from uuid import UUID

from django.db import transaction

from .common import audit, limit, one, require
from .home_location_models import HomeFavorite
from .models import Home
from .zones import centers

ROUTES = {"me/home-locations": "GET POST"}


@transaction.atomic
def handle(r, p, id, s, d):
    require(s.role == "parent", "Espace parent uniquement.", 403)
    require(not r.query_params)
    owned = Home.objects.filter(owner=s.owner, archived=False)
    if r.method == "POST":
        limit("home-favorite:" + str(s.owner_id), 90, 600)
        require(
            set(d) == {"home", "version", "favorite"}
            and type(d["favorite"]) is bool
            and type(d["version"]) is int
            and isinstance(d["home"], str)
        )
        try:
            key = UUID(d["home"])
        except ValueError:
            require(False)
        home = one(owned.select_for_update(), pk=key)
        favorite = HomeFavorite.objects.filter(home=home).first() or HomeFavorite(
            home=home
        )
        require(
            favorite.version == d["version"],
            "Choix modifié ailleurs. Actualisez pour le retrouver.",
            409,
        )
        if favorite.enabled != d["favorite"]:
            favorite.enabled = d["favorite"]
            favorite.version += 1
            favorite.save()
            audit(
                s.owner,
                (
                    "Lieu ajouté aux favoris"
                    if favorite.enabled
                    else "Lieu retiré des favoris"
                ),
                home,
            )
    else:
        require(not d)

    places = [
        dict(
            id=key,
            label=label,
            area=area,
            confirmed=confirmed,
            favorite=bool(enabled),
            version=version or 0,
        )
        for key, label, area, confirmed, enabled, version in owned.order_by(
            "label", "pk"
        ).values_list(
            "id",
            "label",
            "area",
            "confirmed",
            "homefavorite__enabled",
            "homefavorite__version",
        )
    ]
    zones = [
        dict(area=area, lon=lon, lat=lat)
        for area, (lon, lat) in sorted(centers(s.owner.fixture).items())
    ]
    return dict(items=places, zones=zones)
