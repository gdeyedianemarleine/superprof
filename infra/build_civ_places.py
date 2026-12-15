"""Build a local gazetteer from the GeoNames Côte d’Ivoire country dump."""

import hashlib
import io
import json
import sys
import urllib.request
import zipfile
from pathlib import Path

URL = "https://download.geonames.org/export/dump/CI.zip"
DEST = Path(__file__).resolve().parents[1] / "apps/services/api/core/civ_places.json"
KINDS = {
    "PPL": "localité",
    "PPLL": "localité",
    "PPLX": "quartier",
    **dict.fromkeys(["PPLC", "PPLA", "PPLA2", "PPLA3", "PPLA4"], "ville"),
}


def convert(data):
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        raw = archive.read("CI.txt")
    rows = [line.split("\t") for line in raw.decode().splitlines()]
    districts = {r[10]: r[1] for r in rows if r[7] == "ADM1"}
    districts["98"] = "Yamoussoukro"
    regions = {(r[10], r[11]): r[1] for r in rows if r[7] == "ADM2"}
    items = []
    for row in rows:
        if row[8] != "CI" or row[6] != "P" or row[7] not in KINDS:
            continue
        district, region = row[10:12]
        area = regions.get((district, region), districts.get(district, "Côte d’Ivoire"))
        lat, lon = map(float, row[4:6])
        if not (4 <= lat <= 11 and -9 <= lon <= -2):
            raise ValueError(f"Point à vérifier pour {row[0]}")
        items.append([row[1], KINDS[row[7]], area, lat, lon, int(row[0])])
    if len(items) < 11000 or not any(p[5] == 2288105 for p in items):
        raise ValueError("Extrait incomplet")
    return dict(
        source="GeoNames",
        license="CC BY 4.0",
        url=URL,
        licenseUrl="https://creativecommons.org/licenses/by/4.0/",
        sha256=hashlib.sha256(raw).hexdigest(),
        items=sorted(items, key=lambda p: p[5]),
    )


if __name__ == "__main__":
    if len(sys.argv) == 2:
        data = Path(sys.argv[1]).read_bytes()
    else:
        with urllib.request.urlopen(URL, timeout=60) as response:
            data = response.read()
    result = convert(data)
    DEST.write_text(
        json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    print(len(result["items"]), "lieux")
