"""Textes authentifiés. Une révision enregistrée ne change jamais."""

import re

from django.db import transaction
from django.db.models import F, Q
from django.utils.text import slugify

from . import contact
from .contact import public_contact as public_contact
from .cms_models import CmsEntry, CmsRevision
from .common import audit, limit, now, one, require
from .public_text import clean_public

ROUTES = {
    **contact.ROUTES,
    "cms": "GET",
    "admin/cms": "GET POST",
    "admin/cms/<uuid:id>": "GET POST",
}
KINDS = ("page", "article", "faq", "cgu", "privacy", "testimonial", "home")
FIELDS = {"title", "description", "body"}


def content(d):
    return dict(
        title=clean_public(d["title"], 140),
        description=(
            clean_public(d["description"], 180) if d["description"] != "" else ""
        ),
        body=clean_public(d["body"], 12000),
    )


def view(row, editor):
    entry = row.entry
    data = dict(
        id=entry.id,
        slug=entry.slug,
        kind=entry.kind,
        number=row.number,
        title=row.title,
        description=row.description,
        body=row.body,
        published_at=entry.published_at,
    )
    if editor:
        data.update(
            version=entry.version,
            created=row.created,
            published=entry.published,
            latest=entry.latest,
        )
    return data


def listing(params, entries, editor, identifier):
    require(set(params) <= {"page", "kind", "q", "slug"})
    require(all(len(params.getlist(k)) == 1 for k in params))
    page = params.get("page", "1")
    require(re.fullmatch(r"[1-9][0-9]{0,6}", page))
    page = int(page)
    if identifier:
        require(set(params) <= {"page"})
        entries = entries.filter(pk=identifier)
        require(entries.exists(), "Contenu introuvable.", 404)
    if "kind" in params:
        require(params["kind"] in KINDS)
        entries = entries.filter(kind=params["kind"])
    if "slug" in params:
        require(re.fullmatch("[a-z0-9_-]{1,90}", params["slug"]))
        entries = entries.filter(slug=params["slug"])
    rows = CmsRevision.objects.select_related("entry").filter(entry__in=entries)
    if not identifier:
        rows = rows.filter(number=F("entry__latest" if editor else "entry__published"))
    if "q" in params:
        term = params["q"].strip()
        require(0 < len(term) <= 80 and "\x00" not in term)
        rows = rows.filter(Q(title__icontains=term) | Q(description__icontains=term))
    rows = rows.order_by("-created" if editor else "-entry__published_at", "id")
    offset = (page - 1) * 12
    batch = list(rows[offset : offset + 13])
    return dict(
        items=[view(row, editor) for row in batch[:12]],
        page=page,
        more=len(batch) > 12,
        updated=now(),
    )


@transaction.atomic
def handle(r, p, id, s, d):
    editor = p != "cms"
    if editor:
        require(
            s.role == "admin" and s.owner.roles == ["admin"],
            "Administration requise.",
            403,
        )
    else:
        require(s.role in ("parent", "teacher", "admin"), "Accès refusé.", 403)
    if p in contact.ROUTES:
        return contact.handle(r, id, s, d)
    entries = CmsEntry.objects.filter(fixture=s.owner.fixture)
    if r.method == "GET":
        return listing(r.query_params, entries, editor, id)
    require(editor, "Administration requise.", 403)
    limit(f"cms-write:{s.owner.pk}", 60, 600)
    if not id:
        require(set(d) == FIELDS | {"kind", "slug"} and d["kind"] in KINDS)
        values = content(d)
        require(isinstance(d["slug"], str) and len(d["slug"]) <= 90)
        slug = slugify(d["slug"] or values["title"])[:90]
        require(slug, "Renseignez un identifiant lisible.")
        require(
            not entries.filter(slug=slug).exists(), "Identifiant déjà utilisé.", 409
        )
        entry = CmsEntry.objects.create(
            fixture=s.owner.fixture, kind=d["kind"], slug=slug
        )
        CmsRevision.objects.create(entry=entry, number=1, **values)
        operation = "Création CMS"
    else:
        entry = one(entries.select_for_update(), pk=id)
        require(
            type(d.get("version")) is int and d["version"] == entry.version,
            "Contenu modifié. Actualisez avant de poursuivre.",
            409,
        )
        base = {"version", "action"}
        if d["action"] == "save":
            require(set(d) == base | FIELDS)
            entry.latest += 1
            CmsRevision.objects.create(entry=entry, number=entry.latest, **content(d))
            operation = "Révision CMS"
        elif d["action"] == "publish":
            require(set(d) == base | {"number"} and type(d["number"]) is int)
            require(1 <= d["number"] <= entry.latest and entry.published != d["number"])
            entry.published = d["number"]
            entry.published_at = now()
            operation = "Publication CMS"
        else:
            require(set(d) == base and d["action"] == "withdraw" and entry.published)
            entry.published = entry.published_at = None
            operation = "Retrait CMS"
        entry.version += 1
        entry.save(update_fields=["latest", "published", "published_at", "version"])
    audit(s.owner, operation, entry)
    return dict(id=entry.pk, version=entry.version)


def public_pages(r):
    require(r.method == "GET", "Lecture seule.", 405)
    return listing(r.query_params, CmsEntry.objects.filter(fixture=False), False, None)
