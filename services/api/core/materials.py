"""Fiches pédagogiques privées, accessibles par autorisation éphémère."""

import re
import secrets
import unicodedata

from cryptography.fernet import InvalidToken
from django.core.cache import cache
from django.db import transaction

from .common import audit, banned, digest, limit, now, one, open_box, require, seal, sec
from .lessons import BEFORE, RUN, CHECK, DONE, visible
from .material_models import Material
from . import material_scan
from .models import Session
from .public_text import WARNING, has_contact

LIST = "materials/<uuid:id>"
ROUTES = {
    LIST: "GET POST",
    LIST + "/access": "POST",
    LIST + "/download": "POST",
    LIST + "/remove": "DELETE",
}
MAX_BYTES = 32768
MAX_FILES = 5
TTL = 60
INVALID = "Utilisez du texte brut UTF-8 sans balises ni caractères de contrôle."
MARKUP = re.compile(r"<(?:[a-zA-Z/!?])[^>\n]*>|(?:javascript|data|vbscript)\s*:", re.I)


def check_title(title):
    require(
        isinstance(title, str) and 0 < len(title) <= 80 and title.strip(),
        "Saisissez un titre de 1 à 80 caractères.",
    )
    title = title.strip(" ")
    require(all(c.isprintable() or c in "\u00a0\u202f" for c in title), INVALID)
    normalized = unicodedata.normalize("NFKC", title)
    require(not MARKUP.search(normalized), INVALID)
    require(not has_contact(normalized), WARNING)
    return title


def analyze(title, text):
    title = check_title(title)
    require(
        isinstance(text, str)
        and text.strip()
        and len(text.encode("utf-8")) <= MAX_BYTES,
        "Texte requis, 32 Kio au maximum.",
    )
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    require(all(c.isprintable() or c in "\n\t\u00a0\u202f" for c in text), INVALID)
    combined = unicodedata.normalize("NFKC", title + "\n" + text)
    require(
        not MARKUP.search(combined)
        and not text.lstrip().startswith(("%PDF-", "{\\rtf", "#!", "-----BEGIN ")),
        INVALID,
    )
    require(not has_contact(combined), WARNING)
    return title, text


def submit(b, s, d):
    require(s.role == "teacher", "Seul le répétiteur peut ajouter une fiche.", 403)
    require(set(d) in ({"title", "text"}, {"title", "format", "base64"}))
    limit(f"materials-write:{s.owner_id}", 30, 600)
    binary = "format" in d
    if binary:
        name = check_title(d["title"])
        body, size = material_scan.process(d["format"], d["base64"])
        title = dict(title=name, format=body["format"])
        fingerprint = digest(f"binary:{b.pk}:{name}\0{body['format']}:{d['base64']}")
        # Une annulation, une révocation ou un blocage pendant l’analyse
        # doit primer sur la tentative de dépôt.
        b = authorize(s, LIST, b.pk, lock=True)
    else:
        title, body = analyze(d["title"], d["text"])
        size = len(body.encode("utf-8"))
        fingerprint = digest(f"material:{b.pk}:{title}\0{body}")
    existing = (
        b.materials.filter(fingerprint=fingerprint).values_list("pk", flat=True).first()
    )
    if existing:
        return dict(id=existing)
    require(b.materials.count() < MAX_FILES, "Cinq fiches au maximum par séance.", 409)
    item = b.materials.create(
        title=seal(title),
        body=seal(body),
        fingerprint=fingerprint,
        size=size,
    )
    audit(s.owner, "Fiche pédagogique ajoutée", b, b.quote.parent)
    return dict(id=item.pk)


def read(value):
    try:
        return open_box(value)
    except InvalidToken:
        require(False, "Fiche indisponible. Contactez l’assistance.", 503)


def token_key(s, item, token):
    # Une URL, un journal HTTP ou le cache ne doivent pas contenir le jeton.
    return "material:" + digest(f"{s.pk}:{item.pk}:{token}")


def metadata(item):
    raw = read(item.title)
    return raw if isinstance(raw, dict) else dict(title=raw)


def authorize(s, p, id, lock):
    # Verrou commun aux changements d'état, au blocage et aux ajouts concurrents.
    scope = visible(s).select_related("tutor", "quote__parent")
    if lock:
        scope = scope.select_for_update(of=("self",))
    if p == LIST:
        b = one(scope, pk=id)
    else:
        b = one(scope, materials__pk=id)
    require(
        b.state in BEFORE + [RUN, CHECK, DONE],
        "Fiches indisponibles pour cette séance.",
        409,
    )
    require(
        b.tutor.active
        and b.tutor.approved
        and b.quote.parent.active
        and not banned(b.tutor, b.quote.parent),
        "Partage suspendu.",
        403,
    )
    require(
        Session.objects.filter(
            pk=s.pk, owner=s.owner, role=s.role, expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    return b


@transaction.atomic
def handle(r, p, id, s, d):
    require(not r.query_params)
    limit(f"materials-read:{s.owner_id}", 120, 60)
    scanning = p == LIST and r.method == "POST" and "format" in d
    b = authorize(s, p, id, lock=not scanning)
    if p == LIST:
        if r.method == "POST":
            return submit(b, s, d)
        require(not d)
        items = [
            dict(id=i.pk, created=i.created, size=i.size, **metadata(i))
            for i in b.materials.only("id", "title", "created", "size").order_by(
                "-created", "pk"
            )
        ]
        return dict(
            items=items,
            can_upload=s.role == "teacher" and len(items) < MAX_FILES,
            limit=MAX_FILES,
            max_bytes=MAX_BYTES,
            max_binary_bytes=material_scan.MAX_BINARY_BYTES,
            binary_enabled=bool(material_scan.configuration()),
        )
    item = one(Material.objects.defer("body"), booking=b, pk=id)
    if p.endswith("/remove"):
        require(s.role == "teacher", "Retrait réservé au répétiteur.", 403)
        require(not d)
        item.delete()
        audit(s.owner, "Fiche pédagogique retirée", b, b.quote.parent)
        return dict(removed=True)
    if p.endswith("/access"):
        require(not d)
        token = secrets.token_urlsafe(32)
        expires = now() + sec(TTL)
        cache.set(token_key(s, item, token), True, TTL)
        return dict(access_token=token, expires=expires)
    require(
        set(d) == {"token"} and isinstance(d["token"], str) and len(d["token"]) == 43
    )
    # DELETE atomique Redis. Un jeton ne permet qu'une lecture.
    require(
        cache.delete(token_key(s, item, d["token"])),
        "Accès expiré ou déjà utilisé. Rouvrez la fiche.",
        403,
    )
    body = read(item.body)
    audit(s.owner, "Fiche pédagogique consultée", item)
    if isinstance(body, dict):
        return dict(filename=f"fiche-{item.pk}.{body['format']}", **body)
    return dict(text=body, filename=f"fiche-{item.pk}.txt")
