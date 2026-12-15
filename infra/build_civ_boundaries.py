"""Extract closed, structurally valid OSM level 8 administrative polygons."""

from collections import defaultdict
import hashlib
import json
from pathlib import Path
import sys

from django.contrib.gis.geos import MultiPolygon, Polygon
import osmium

DEST = Path(__file__).resolve().parents[1] / "apps/services/api/core/civ_boundaries.json"
TOLERANCE = 0.00027


def rings(paths):
    """Join outer ways by node ID. Refuse open or ambiguous junctions."""
    edges = defaultdict(list)
    remaining = dict(enumerate(paths))
    for key, path in remaining.items():
        if len(path) < 2:
            return
        edges[path[0]].append(key)
        edges[path[-1]].append(key)
    if any(len(keys) != 2 for keys in edges.values()):
        return
    result = []
    while remaining:
        _, first = remaining.popitem()
        line = list(first)
        while line[-1] != line[0]:
            key = next((i for i in edges[line[-1]] if i in remaining), None)
            if key is None:
                return
            segment = remaining.pop(key)
            if segment[0] != line[-1]:
                segment = segment[::-1]
            line.extend(segment[1:])
        if len(line) < 4:
            return
        result.append(line)
    return result


def relations(path):
    for rel in osmium.FileProcessor(path, osmium.osm.RELATION):
        tags = rel.tags
        if not (
            tags.get("admin_level") == "8"
            and tags.get("boundary") == "administrative"
            and tags.get("name")
        ):
            continue
        members = [m for m in rel.members if m.type != "n"]
        # Never convert holes or nested relations into filled polygons.
        if not members or any(
            m.type != "w" or m.role not in ("", "outer") for m in members
        ):
            continue
        uncertain = (
            any(k.k.lower() == "fixme" for k in tags)
            or tags.get("type") not in ("boundary", "multipolygon")
            or any(not m.role for m in members)
        )
        yield tags["name"], rel.id, [m.ref for m in members], uncertain


def convert(path):
    candidates = list(relations(path))
    wanted = {w for _, _, ways, _ in candidates for w in ways}
    coords = {}
    ways = {}
    stream = (
        osmium.FileProcessor(path)
        .with_locations()
        .with_filter(osmium.filter.EntityFilter(osmium.osm.WAY))
    )
    for way in stream:
        if way.id not in wanted or not all(n.location.valid() for n in way.nodes):
            continue
        ways[way.id] = [n.ref for n in way.nodes]
        coords.update((n.ref, (n.lon, n.lat)) for n in way.nodes)
    items = []
    for name, identifier, members, uncertain in candidates:
        if len(set(members)) != len(members):
            continue
        lines = rings([ways.get(w, []) for w in members])
        if not lines:
            continue
        parts = [Polygon([coords[n] for n in line]) for line in lines]
        geom = parts[0] if len(parts) == 1 else MultiPolygon(*parts)
        if not geom.valid or geom.empty:
            continue
        reduced = geom.simplify(TOLERANCE, preserve_topology=True)
        if not reduced.valid or reduced.empty:
            continue
        items.append([name, identifier, json.loads(reduced.geojson), uncertain])
    if not any(row[1] == 19619172 for row in items):
        raise ValueError("Grand-Lahou à contrôler")
    with open(path, "rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest()
    return dict(
        source="© les contributeurs d’OpenStreetMap",
        license="ODbL 1.0",
        url="https://download.geofabrik.de/africa/ivory-coast-latest.osm.pbf",
        licenseUrl="https://www.openstreetmap.org/copyright",
        sha256=digest,
        toleranceDegrees=TOLERANCE,
        items=sorted(items, key=lambda row: row[1]),
    )


if __name__ == "__main__":
    result = convert(sys.argv[1])
    DEST.write_text(
        json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    print(len(result["items"]), "relations")
