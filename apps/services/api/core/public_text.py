"""Contact direct hors plateforme dans les champs partagés entre adultes.

La détection couvre les formats usuels. Elle ne remplace pas le signalement ou
la relecture humaine des présentations. Aucun texte original dans les erreurs.
"""

import re
import unicodedata

from .common import clean, require

MASKED = "Coordonnées masquées"
WARNING = (
    "Retirez les coordonnées personnelles, les liens et les identifiants de "
    "messagerie. Utilisez la discussion MINPROF."
)

# Chercher sur une copie normalisée uniquement. Conserver l’orthographe d’origine.
_DATE_TIME = re.compile(
    r"\b(?:\d{1,2}[/.-]\d{1,2}[/.-]20\d{2}|20\d{2}-\d{2}-\d{2})"
    r"(?=\s+(?:[01]?\d|2[0-3])\s*(?:h|:)\s*[0-5]\d\b)"
)
_PHONE = re.compile(r"\d(?:[\s./()_\-‐‑–—]*\d){9}")
_CONTACT = re.compile(
    r"@\s*[\w.+-]|\barobase\b"
    r"|\b(?:tel|mailto|sms|geo)\s*:"
    r"|\b(?:https?\s*:\s*/|www\s*\.)"
    r"|\b[\w-]{1,63}\.(?:ci|fr|com|org|net|me|io|ly|app|edu|info|africa|gl|be|co|link|xyz)\b"
    r"|\b(?:whats\s*app|telegram|snapchat|instagram|tiktok|facebook|messenger)\b\s*[:=]\s*\w"
    r"|\b(?:contact|tél(?:éphone)?|tel(?:ephone)?|whats\s*app)\s*\+?\d(?:[\s.-]*\d){7}"
)
_LOCATION = re.compile(
    r"(?<!\d)[+\-−]?\d{1,2}[.,]\d{3,}\s*[,;/ ]\s*[+\-−]?\d{1,3}[.,]\d{3,}"
    r"|\b(?:latitude|longitude|gps|lat|lng|lon)\s*[:=]?\s*[+\-−]?\d+[.,]\d+"
    r"|\b(?:rue|avenue|boulevard|impasse|lot|îlot|ilot|villa|porte|appartement)"
    r"\s+(?:n[°ºo]\s*)?[a-z]?\s*\d+\b"
    r"|\b\d{1,4}\s*,?\s+(?:rue|avenue|boulevard|impasse)\b"
)


def has_contact(value):
    text = "".join(
        ch
        for ch in unicodedata.normalize("NFKC", value).casefold()
        if unicodedata.category(ch) not in {"Cf", "Mn"}
    )
    return bool(
        _PHONE.search(_DATE_TIME.sub(" date ", text))
        or _CONTACT.search(text)
        or _LOCATION.search(text)
    )


def clean_public(value, limit=100):
    text = clean(value, limit)
    require("\x00" not in text)
    require(not has_contact(text), WARNING)
    return text


def display_public(value):
    """Masquer tout le champ historique sans altérer les preuves de modération."""
    return MASKED if has_contact(value) else value
