"""Limites administratives OSM indicatives. Aucun cache de positions personnelles."""

import json
from collections import defaultdict
from functools import lru_cache
from pathlib import Path

# Coordonnées OSM en dix-millionièmes de degré pour des tests de bord exacts.
SCALE = 10_000_000
STEP = SCALE // 5
UNKNOWN = ("", 0, False)


def build_grid(items):
    grid = defaultdict(list)
    for name, identifier, geometry, uncertain in items:
        polygons = geometry["coordinates"]
        if geometry["type"] == "Polygon":
            polygons = [polygons]
        elif geometry["type"] != "MultiPolygon":
            raise ValueError("Géométrie de limite invalide.")
        for polygon in polygons:
            rings = [
                [(round(lon * SCALE), round(lat * SCALE)) for lon, lat in ring]
                for ring in polygon
            ]
            xs, ys = zip(*rings[0])
            bounds = min(xs), min(ys), max(xs), max(ys)
            record = (bounds, rings, (name, identifier, uncertain))
            for x in range(bounds[0] // STEP, bounds[2] // STEP + 1):
                for y in range(bounds[1] // STEP, bounds[3] // STEP + 1):
                    grid[x, y].append(record)
    return dict(grid)


@lru_cache(maxsize=1)
def index():
    data = Path(__file__).with_name("civ_boundaries.json")
    return build_grid(json.loads(data.read_text("utf8"))["items"])


def inside(rings, x, y):
    # Règle pair-impair, incluant les éventuelles enclaves. None sur la frontière.
    odd = False
    for ring in rings:
        ax, ay = ring[-1]
        for bx, by in ring:
            if ay <= y <= by or by <= y <= ay:
                cross = (bx - ax) * (y - ay) - (by - ay) * (x - ax)
                if cross == 0 and min(ax, bx) <= x <= max(ax, bx):
                    return None
                if (ay > y) != (by > y) and (cross > 0) == (by > ay):
                    odd = not odd
            ax, ay = bx, by
    return odd


def resolve(lat, lon):
    x, y = round(lon * 1000) * 10_000, round(lat * 1000) * 10_000
    result = UNKNOWN
    for (west, south, east, north), rings, zone in index().get(
        (x // STEP, y // STEP), ()
    ):
        if not (west <= x <= east and south <= y <= north):
            continue
        match = inside(rings, x, y)
        if match is None:
            return UNKNOWN
        if match:
            if result not in (UNKNOWN, zone):
                return UNKNOWN
            result = zone
    return result
