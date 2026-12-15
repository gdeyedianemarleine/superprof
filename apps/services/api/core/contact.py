"""Boîte de contact privée. Seule une consultation explicite révèle le contenu."""

import os
import re
from ipaddress import ip_address

from django.core.validators import validate_email

from .cms_models import ContactRequest
from .common import audit, clean, digest, limit, one, open_box, require, seal

ROUTES = {"admin/contact": "GET", "admin/contact/<uuid:id>": "GET POST"}
ACTIONS = {
    "active": "Prise en charge contact",
    "closed": "Clôture contact",
    "spam": "Indésirable contact",
}
TRANSITIONS = {"new": ("active", "spam"), "active": ("closed", "spam")}


def source(r):
    address = r.META.get("REMOTE_ADDR") or "unknown"
    if os.getenv("VERCEL") == "1":
        address = r.headers.get("X-Vercel-Forwarded-For", address)
    try:
        return str(ip_address(address.split(",")[0].strip()))
    except ValueError:
        return "unknown"


def public_contact(r):
    require(r.method == "POST", "Envoi uniquement.", 405)
    limit("contact-source:" + digest(source(r)), 12, 600)
    d = r.data
    require(
        isinstance(d, dict) and set(d) == {"email", "subject", "message", "consent"}
    )
    require(
        d["consent"] is True, "Votre accord est nécessaire pour traiter la demande."
    )
    email = clean(d["email"], 254)
    validate_email(email)
    subject = clean(d["subject"], 100)
    message = clean(d["message"], 2000)
    require(all(c.isprintable() for c in email + subject))
    require(all(c.isprintable() or c in "\r\n\t" for c in message))
    require(len(message) >= 10, "Précisez votre demande en 10 caractères minimum.")
    limit("contact-email:" + digest(email.casefold()), 3, 3600)
    request = ContactRequest.objects.create(
        payload=seal(dict(email=email, subject=subject, message=message))
    )
    return {"id": request.pk}


def summary(item):
    return dict(
        id=item.pk,
        created=item.created,
        updated=item.updated,
        state=item.state,
        version=item.version,
    )


def handle(r, id, s, d):
    require(not s.owner.fixture, "Accès réservé à l’administration réelle.", 403)
    items = ContactRequest.objects
    params = r.query_params
    if not id:
        require(set(params) <= {"page", "state"})
        require(all(len(params.getlist(k)) == 1 for k in params))
        if "state" in params:
            require(params["state"] in {"new", *ACTIONS})
            items = items.filter(state=params["state"])
        page = params.get("page", "1")
        require(re.fullmatch(r"[1-9][0-9]{0,6}", page))
        offset = (int(page) - 1) * 12
        rows = list(items.order_by("-created", "id")[offset : offset + 13])
        return dict(items=[summary(row) for row in rows[:12]], more=len(rows) > 12)
    require(not params)
    if r.method == "GET":
        item = one(items, pk=id)
        if not item.payload:
            return summary(item)
        audit(s.owner, "Lecture contact", item)
        return summary(item) | open_box(item.payload)
    item = one(items.select_for_update(), pk=id)
    require(set(d) == {"state", "version"} and type(d["version"]) is int)
    require(item.version == d["version"], "Demande modifiée. Actualisez la liste.", 409)
    require(d["state"] in TRANSITIONS.get(item.state, ()))
    item.state = d["state"]
    if item.state in ("closed", "spam"):
        item.payload = ""
    item.version += 1
    item.save()
    audit(s.owner, ACTIONS[item.state], item)
    return summary(item)
