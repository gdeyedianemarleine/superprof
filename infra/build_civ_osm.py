"""Extract named OSM district points from Geofabrik's Côte d’Ivoire PBF."""

import hashlib
import json
import sys
from pathlib import Path

import osmium

DEST = Path(__file__).resolve().parents[1] / "apps/services/api/core/civ_osm.json"
KINDS = {
    "suburb": "quartier",
    "quarter": "quartier",
    "neighbourhood": "sous-quartier",
    "city_block": "sous-quartier",
}


def convert(path):
    stream = osmium.FileProcessor(path, osmium.osm.NODE).with_filter(
        osmium.filter.KeyFilter("place")
    )
    items = []
    for node in stream:
        kind = KINDS.get(node.tags["place"])
        name = node.tags.get("name:fr") or node.tags.get("name")
        if not kind or not name or "fixme" in node.tags or "FIXME" in node.tags:
            continue
        lat, lon = node.location.lat, node.location.lon
        if not (4 <= lat <= 11 and -9 <= lon <= -2):
            continue
        area = node.tags.get("is_in", "").replace(";", ", ") or "Côte d’Ivoire"
        items.append([name.strip(), kind, area, lat, lon, -node.id])
    if len(items) < 400:
        raise ValueError("Extrait incomplet")
    with open(path, "rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest()
    return dict(
        source="© les contributeurs d’OpenStreetMap",
        license="ODbL 1.0",
        url="https://download.geofabrik.de/africa/ivory-coast-latest.osm.pbf",
        licenseUrl="https://www.openstreetmap.org/copyright",
        sha256=digest,
        items=sorted(items, key=lambda p: -p[5]),
    )


if __name__ == "__main__":
    result = convert(sys.argv[1])
    DEST.write_text(
        json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    print(len(result["items"]), "lieux")
