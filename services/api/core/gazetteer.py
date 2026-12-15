"""Répertoire local GeoNames. Les requêtes de recherche ne sont jamais mémorisées."""

from bisect import bisect_left
from collections import defaultdict
from functools import lru_cache
from pathlib import Path
import json
import math
import unicodedata


def normalize(name):
    return "".join(
        c for c in unicodedata.normalize("NFKD", name.casefold()) if c.isalnum()
    )


def cell(lat, lon):
    # À la latitude de la Côte d’Ivoire, une maille mesure plus de 21 km.
    return math.floor(lat * 5), math.floor(lon * 5)


@lru_cache(maxsize=1)
def catalog():
    raw = json.loads(Path(__file__).with_name("civ_places.json").read_text("utf8"))
    osm = Path(__file__).with_name("civ_osm.json")
    if osm.exists():
        raw["items"].extend(json.loads(osm.read_text("utf8"))["items"])
    places, grid, names = {}, defaultdict(list), []
    for name, kind, region, lat, lon, identifier in raw["items"]:
        places[identifier] = dict(
            name=name, kind=kind, region=region or "", lat=lat, lon=lon, id=identifier
        )
        grid[cell(lat, lon)].append(identifier)
        names.append((normalize(name), identifier))
    return places, grid, sorted(names)


def search(prefix):
    places, _, names = catalog()
    start = bisect_left(names, (prefix,))
    items = []
    for i in range(start, min(start + 25, len(names))):
        key, identifier = names[i]
        if not key.startswith(prefix):
            break
        items.append(places[identifier])
    return items


def nearest(lat, lon):
    places, grid, _ = catalog()
    x, y = cell(lat, lon)
    best = None
    threshold = city_threshold = 15_000
    city = ""
    for i in range(x - 1, x + 2):
        for j in range(y - 1, y + 2):
            for identifier in grid.get((i, j), ()):
                p = places[identifier]
                a = math.sin(math.radians(p["lat"] - lat) / 2) ** 2
                a += (
                    math.cos(math.radians(lat))
                    * math.cos(math.radians(p["lat"]))
                    * math.sin(math.radians(p["lon"] - lon) / 2) ** 2
                )
                distance = 12_742_000 * math.asin(math.sqrt(a))
                if p["kind"] == "ville" and distance <= city_threshold:
                    city_threshold = distance
                    city = p["name"]
                if distance <= threshold:
                    threshold = distance
                    best = dict(p, distance_m=round(distance))
    if best:
        best["nearby_city"] = city if city != best["name"] else ""
    return best
