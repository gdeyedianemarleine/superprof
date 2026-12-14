"""National context only. Loading an overview never contacts the provider."""

import csv
import io
import json
import math
from datetime import date
from pathlib import Path
from urllib.request import urlopen
from zipfile import ZipFile

from django.core.cache import cache
from django.utils.timezone import now
from redis.exceptions import RedisError

COUNTRY = "CIV"
SOURCE = "Banque mondiale · UNESCO ISU"
PAGE = "https://data.worldbank.org/indicator/{}?locations=CI"
SERIES = {
    "SE.PRM.CMPT.ZS": "Achèvement du primaire",
    "SE.SEC.CMPT.LO.ZS": "Achèvement du premier cycle secondaire",
    "SE.SEC.ENRR": "Taux brut de scolarisation au secondaire",
}
FALLBACK = Path(__file__).with_name("education_civ.json")
CACHE_KEY = "education:civ:wdi:v2"
MAX_BYTES = 2_000_000


def parse_archive(code, raw):
    """Read only the WDI data CSV without extracting files onto disk."""
    label = SERIES[code]
    with ZipFile(io.BytesIO(raw)) as archive:
        files = [
            m
            for m in archive.infolist()
            if m.filename.startswith(f"API_{code}_DS2_") and m.filename.endswith(".csv")
        ]
        if len(files) != 1 or files[0].file_size > MAX_BYTES:
            raise ValueError("Archive WDI invalide")
        with archive.open(files[0]) as source:
            rows = list(csv.reader(io.TextIOWrapper(source, encoding="utf-8-sig")))
    if (
        len(rows) < 6
        or rows[0][:2] != ["Data Source", "World Development Indicators"]
        or rows[2][:1] != ["Last Updated Date"]
    ):
        raise ValueError("Source WDI inattendue")
    updated = date.fromisoformat(rows[2][1])
    header = rows[4]
    if (
        header[:4]
        != ["Country Name", "Country Code", "Indicator Name", "Indicator Code"]
        or updated > now().date()
    ):
        raise ValueError("Structure ou date WDI invalide")
    matches = [r for r in rows[5:] if len(r) >= 4 and r[1] == COUNTRY and r[3] == code]
    if len(matches) != 1 or len(matches[0]) != len(header):
        raise ValueError("Série ivoirienne absente ou ambiguë")
    history = []
    previous = 0
    for key, number in zip(header[4:], matches[0][4:]):
        if not key and not number:
            continue
        year = int(key)
        if not previous < year <= updated.year or year < 1960:
            raise ValueError("Chronologie invalide")
        previous = year
        if not number:
            continue
        value = float(number)
        # Gross rates may exceed 100 percent because ages vary.
        if not math.isfinite(value) or value < 0:
            raise ValueError("Taux invalide")
        history.append(dict(year=year, value=value))
    if not history:
        raise ValueError("Aucune observation")
    return dict(
        code=code,
        label=label,
        unit="%",
        url=PAGE.format(code),
        updated_at=updated.isoformat(),
        history=history[-10:],
        **history[-1],
    )


def download(code):
    url = f"https://api.worldbank.org/v2/en/indicator/{code}?downloadformat=csv"
    with urlopen(url, timeout=15) as response:
        raw = response.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES:
        raise ValueError("Archive trop volumineuse")
    return parse_archive(code, raw)


def compose(indicators):
    return dict(
        country=COUNTRY,
        source=SOURCE,
        source_url="https://data.worldbank.org/country/cote-divoire",
        retrieved_at=now().date().isoformat(),
        license="CC BY 4.0",
        indicators=indicators,
    )


def refresh():
    report = compose([download(code) for code in SERIES])
    previous = {item["code"]: item for item in overview()["indicators"]}
    for item in report["indicators"]:
        prior = previous[item["code"]]
        if item["year"] < prior["year"] or item["updated_at"] < prior["updated_at"]:
            raise ValueError("Version antérieure aux données disponibles")
    cache.set(CACHE_KEY, report, timeout=30 * 86400)
    return report


def overview():
    try:
        current = cache.get(CACHE_KEY)
    except (RedisError, OSError):
        current = None
    if (
        isinstance(current, dict)
        and current.get("country") == COUNTRY
        and [row["code"] for row in current.get("indicators", [])] == list(SERIES)
    ):
        return dict(current, cached=True)
    return dict(json.loads(FALLBACK.read_text(encoding="utf8")), cached=False)
