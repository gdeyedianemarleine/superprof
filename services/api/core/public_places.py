"""Repères publics utilisés pour estimer la zone de recherche à Cocody."""

from functools import lru_cache
from pathlib import Path
import json
import math

from .common import require


@lru_cache(maxsize=1)
def places():
    path = Path(__file__).with_name("landmarks.json")
    if not path.exists():
        return {}
    items = {}
    for item in json.loads(path.read_text(encoding="utf8")):
        lat, lon = item["lat"], item["lon"]
        # Filtre conservateur. Le contrôle spatial définitif est réalisé avec PostGIS.
        if math.hypot(lat - 5.35, lon + 3.99) * 111400 > 5000:
            continue
        items[item["id"]] = item
    return items


def options():
    return [
        dict(id=k, label=v["label"], source=v["source"]) for k, v in places().items()
    ]


def resolve(data):
    identifier = data.get("near")
    require(
        isinstance(identifier, str)
        and identifier in places()
        and data.get("area") == "Cocody"
        and data.get("confirmed") is False
        and not any(key in data for key in ("landmark", "lat", "lon")),
        "Ce repère sert uniquement à rechercher autour de Cocody.",
    )
    item = places()[identifier]
    return item["lon"], item["lat"]
