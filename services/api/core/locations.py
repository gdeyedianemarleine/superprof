"""Recherche nationale distincte du partage de présence d’un répétiteur."""

from .boundaries import resolve
from .common import limit, require, clean
from .gazetteer import nearest, normalize, search

ROUTES = {"locations": "GET", "locations/reverse": "POST"}


def handle(request, path, session, data):
    limit("locations:" + str(session.owner_id), 90, 60)
    if path == "locations":
        q = normalize(clean(request.query_params.get("q"), 80))
        require(len(q) >= 2, "Saisissez au moins deux caractères.")
        return {"items": search(q)}
    require(data.get("consent") is True, "Accord de localisation requis.", 403)
    require(set(data) == {"lat", "lon", "consent"})
    lat, lon = data["lat"], data["lon"]
    require(type(lat) in (int, float) and type(lon) in (int, float))
    require(-90 <= lat <= 90 and -180 <= lon <= 180)
    place = nearest(lat, lon)
    require(place, "Aucun repère répertorié à moins de 15 km.", 404)
    place["boundary"], place["boundary_id"], place["boundary_uncertain"] = resolve(
        lat, lon
    )
    return place
