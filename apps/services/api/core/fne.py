"""Rattachement manuel d’une pièce déjà normalisée. Aucune émission fiscale."""

from hashlib import sha256
import re
from urllib.parse import parse_qsl, unquote, urlencode, urlsplit
from cryptography.fernet import InvalidToken
from django.db import IntegrityError, transaction
from . import billing
from .common import audit, limit, open_box, require, seal
from .family_budget import period
from .fne_models import FiscalLink

ADMIN = "admin/fne"
MINE = "me/fne"
ROUTES = {ADMIN: "GET POST", MINE: "GET"}
HOSTS = {"fne.dgi.gouv.ci", "www.fne.dgi.gouv.ci"}


def _official(url):
    require(
        isinstance(url, str)
        and re.fullmatch(r"https://[!-~]{1,2048}", url)
        and "\\" not in url
        and "#" not in url,
        "Lien HTTPS de vérification DGI requis.",
    )
    parts = urlsplit(url)
    require(
        parts.netloc in HOSTS
        and parts.path.startswith("/")
        and not parts.path.startswith("//")
        and parts.path.strip("/")
        and not re.search(r"%(?![a-fA-F0-9]{2})", url),
        "Utilisez le lien de vérification du portail FNE.",
    )
    # Séparer l’analyse de l’origine du contrôle des données décodées.
    # Refuser les délimiteurs ambigus, les contrôles et le double encodage.
    path = unquote(parts.path, errors="strict")
    require(
        not re.search(r"(?i)%2f", parts.path)
        and not re.search(r"[?#]|(?:^|/)\.{1,2}(?:/|$)", path)
    )
    pairs = parse_qsl(
        parts.query,
        keep_blank_values=True,
        max_num_fields=12,
        strict_parsing=True,
        errors="strict",
    )
    for value in [path, *[v for pair in pairs for v in pair]]:
        require(value.isprintable() and not re.search(r"[\\%:#;]|//", value))
    keys = [key.casefold() for key, _ in pairs]
    require(
        len(set(keys)) == len(keys)
        and all(
            re.fullmatch(r"[a-z0-9._~-]+", k)
            and not re.search(
                "redirect|return|next|target|url|continue|callback|dest|forward|password|session|authorization|access_token|refresh_token",
                k,
            )
            for k in keys
        )
    )
    # L’ordre des paramètres et les deux alias d’hôte ne créent pas de nouvelle pièce.
    return path.rstrip("/") + "?" + urlencode(sorted(pairs))


def _hash(value):
    return sha256(value.encode()).hexdigest()


def _read(link):
    if not link:
        return dict(reference="", url="")
    try:
        data = open_box(link.encrypted)
    except InvalidToken:
        require(False, "Pièce indisponible. Contrôle administratif requis.", 409)
    require(
        isinstance(data, dict)
        and isinstance(data.get("reference"), str)
        and isinstance(data.get("url"), str),
        "Pièce illisible. Contrôle administratif requis.",
        409,
    )
    canonical = _official(data["url"])
    # Les premières pièces de 0038 contiennent seulement le lien et la référence.
    legacy = set(data) == {"reference", "url"}
    if legacy:
        parts = urlsplit(data["url"])
        canonical = unquote(parts.path + "?" + parts.query, errors="strict")
    require(
        (
            legacy
            or (data.get("number") == link.number and data.get("amount") == link.amount)
        )
        and _hash(data["reference"].upper()) == link.reference_hash
        and _hash(canonical) == link.url_hash,
        "Incohérence de la pièce. Contrôle administratif requis.",
        409,
    )
    return dict(reference=data["reference"], url=data["url"])


def _find(owner, month, number):
    require(isinstance(number, str) and re.fullmatch("[RA]-[A-F0-9]{24}", number))
    start, end = period(month)
    kind = "credit" if number.startswith("A-") else "receipt"
    for row in billing._entries(owner, start, end, kind):
        item = billing._document(row)
        if item["number"] == number:
            return item
    require(False, "Justificatif introuvable.", 404)


@transaction.atomic
def handle(r, p, id, s, d):
    admin = p == ADMIN
    allowed = (
        (
            s.role == "admin"
            and s.owner.roles == ["admin"]
            and r.headers.get("X-Mobile") != "1"
        )
        if admin
        else s.role == "parent"
    )
    require(
        allowed and s.sms_verified and not s.owner.fixture and s.owner.active,
        "Accès refusé.",
        403,
    )
    limit(f"fne:{s.owner_id}", 45, 60)
    q = r.query_params
    write = r.method == "POST"
    if write:
        require(admin, "Administration requise.", 403)
        require(
            not q
            and set(d) == {"month", "number", "amount", "checked", "url", "reference"}
            and d["checked"] is True
        )
        params = d
    else:
        require(
            not d
            and set(q) == {"month", "number"}
            and all(len(q.getlist(k)) == 1 for k in q)
        )
        params = q
    item = _find(None if admin else s.owner, params["month"], params["number"])
    number = item["number"]
    original = (
        FiscalLink.objects.filter(number=item["original"]).first()
        if item["original"]
        else None
    )
    link = FiscalLink.objects.filter(number=number).first()
    if write:
        require(
            type(d["amount"]) is int and d["amount"] == item["amount"],
            "Montant différent du justificatif.",
            409,
        )
        require(
            not item["original"] or original,
            "Rattachez la facture d’origine avant l’avoir.",
            409,
        )
        reference = d["reference"]
        require(
            isinstance(reference, str)
            and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._/-]{3,99}", reference),
            "Vérifiez la référence fiscale.",
        )
        url = d["url"]
        canonical = _official(url)
        values = dict(reference=reference, url=url)
        if link:
            require(_read(link) == values, "Une pièce est déjà rattachée.", 409)
        else:
            try:
                with transaction.atomic():
                    link = FiscalLink.objects.create(
                        number=number,
                        amount=item["amount"],
                        reference_hash=_hash(reference.upper()),
                        url_hash=_hash(canonical),
                        encrypted=seal(
                            dict(number=number, amount=item["amount"], **values)
                        ),
                    )
            except IntegrityError:
                require(False, "Pièce déjà rattachée. Actualisez le registre.", 409)
            audit(s.owner, "Rattachement FNE après contrôle manuel", link)
    if link:
        require(
            link.amount == item["amount"],
            "Montant modifié, contrôle administratif requis.",
            409,
        )
        values = _read(link)
        if not write:
            audit(s.owner, "Consultation de la pièce FNE", link)
    else:
        values = dict(reference="", url="")
    return dict(
        number=number,
        amount=item["amount"],
        kind=item["kind"],
        source=item["source"],
        original=item["original"],
        originalReference=_read(original)["reference"],
        linked=bool(link),
        **values,
    )
