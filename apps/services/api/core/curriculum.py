"""Référentiel pédagogique documenté et vérifié par l’équipe, sans import distant."""

from datetime import date
from hashlib import sha256
import json
import re

from django.core.paginator import Paginator
from django.db import IntegrityError, transaction
from django.db.models import F, Q
from django.db.models.fields.json import KT
from django.utils import timezone

from .common import audit, limit, one, require, seal
from .curriculum_models import CurriculumEntry, CurriculumRevision
from .models import Subject
from .public_text import clean_public, has_contact

ADMIN = "admin/curriculum"
EDIT = ADMIN + "/<uuid:id>"
PUBLIC = "me/curriculum"
ROUTES = {ADMIN: "GET POST", EDIT: "GET POST", PUBLIC: "GET"}
KINDS = ("school", "program", "exam")
LIMITS = dict(
    source=200,
    issuer=120,
    locality=80,
    cycle=60,
    grade=40,
    series=40,
    subject=100,
    competency=200,
    objective=300,
)
DETAIL_KEYS = set(LIMITS) | {"documentDate", "examDate", "partner"}


def text(value, size):
    result = clean_public(value, size)
    require(result.isprintable())
    return result


def valid_date(value):
    require(isinstance(value, str))
    stamp = date.fromisoformat(value)
    require(stamp.isoformat() == value, "Date attendue au format AAAA-MM-JJ.")
    return stamp


def year(value):
    require(isinstance(value, str) and re.fullmatch("[0-9]{4}-[0-9]{4}", value))
    first, last = map(int, value.split("-"))
    require(
        first >= 1900 and last == first + 1,
        "Deux années consécutives sont nécessaires.",
    )
    return first


def validate(data):
    kind = data["kind"]
    require(kind in KINDS)
    title = text(data["title"], 120)
    start = year(data["year"])
    raw = data["details"]
    require(
        type(raw) is dict and set(raw) == DETAIL_KEYS and type(raw["partner"]) is bool
    )
    require(
        valid_date(raw["documentDate"]) <= timezone.localdate(),
        "La source doit être déjà disponible.",
    )
    values = dict(
        documentDate=raw["documentDate"],
        examDate=raw["examDate"],
        partner=raw["partner"],
    )
    for field, size in LIMITS.items():
        value = raw[field]
        values[field] = "" if value == "" else text(value, size)
    require(
        values["source"] and values["issuer"], "Source publique et organisme requis."
    )
    subject = None
    agreement = data["agreement"]
    require(isinstance(agreement, str))
    if kind == "school":
        require(
            values["locality"]
            and values["examDate"] == ""
            and all(
                not values[k]
                for k in (
                    "cycle",
                    "grade",
                    "series",
                    "subject",
                    "competency",
                    "objective",
                )
            )
        )
        if values["partner"]:
            require(
                re.fullmatch("[A-Za-z0-9][A-Za-z0-9._/-]{2,79}", agreement),
                "Référence privée de la convention requise.",
            )
        else:
            require(not agreement)
    else:
        require(not agreement and not values["partner"] and not values["locality"])
        require(
            all(
                values[k]
                for k in ("cycle", "grade", "subject", "competency", "objective")
            ),
            "Renseignez le cycle, la classe, la matière, la compétence et l’objectif.",
        )
        subject = one(Subject.objects.filter(active=True), title=values["subject"])
        if kind == "exam":
            exam = valid_date(values["examDate"])
            require(
                exam.year in (start, start + 1),
                "Date hors des deux années sélectionnées.",
            )
        else:
            require(values["examDate"] == "")
    identity = [
        kind,
        data["year"],
        title,
        *[
            values[k]
            for k in ("locality", "cycle", "grade", "series", "subject", "examDate")
        ],
    ]
    key = sha256(
        json.dumps([item.casefold() for item in identity]).encode()
    ).hexdigest()
    return kind, key, title, subject, values, agreement


def view(row, admin):
    result = dict(
        id=row.entry_id,
        kind=row.entry.kind,
        version=row.version,
        title=row.title,
        year=row.year,
        details=row.details,
        published=row.published,
        checked=row.checked,
        created=row.created,
    )
    if admin:
        # La convention et l’identité du contrôleur ne sont jamais renvoyées.
        result["agreementOnFile"] = bool(row.agreement)
    return result


@transaction.atomic
def save(actor, id, data):
    require(type(data.get("version")) is int)
    entry = None
    if id:
        entry = one(CurriculumEntry.objects.select_for_update(), pk=id)
        require(entry.version == data["version"], "Révision obsolète. Actualisez.", 409)
        entry.version += 1
    else:
        require(data["version"] == 0)
    if set(data) == {"withdraw", "version"}:
        require(
            entry and entry.published and data["withdraw"] is True,
            "Fiche déjà retirée.",
            409,
        )
        previous = CurriculumRevision.objects.get(entry=entry, version=data["version"])
        entry.published = False
        entry.save()
        revision = CurriculumRevision.objects.create(
            entry=entry,
            editor=actor,
            subject_id=previous.subject_id,
            title=previous.title,
            version=entry.version,
            year=previous.year,
            published=False,
            checked=False,
            details=previous.details,
            agreement=previous.agreement,
        )
        audit(actor, "Retrait référentiel pédagogique", revision)
        return view(revision, True)
    require(
        set(data)
        == {
            "kind",
            "version",
            "title",
            "year",
            "published",
            "checked",
            "details",
            "agreement",
        }
        and type(data["checked"]) is bool
        and type(data["published"]) is bool
    )
    require(
        not data["published"] or data["checked"],
        "Vérifiez la source et, le cas échéant, la convention avant publication.",
    )
    kind, key, title, subject, details, agreement = validate(data)
    if entry is None:
        entry = CurriculumEntry(kind=kind)
    else:
        require(entry.kind == kind)
    entry.identity = key
    entry.published = data["published"]
    try:
        with transaction.atomic():
            entry.save()
    except IntegrityError:
        require(False, "Cette fiche existe déjà.", 409)
    revision = CurriculumRevision.objects.create(
        entry=entry,
        editor=actor,
        subject=subject,
        title=title,
        version=entry.version,
        year=data["year"],
        published=entry.published,
        checked=data["checked"],
        details=details,
        agreement=seal(dict(reference=agreement)) if agreement else "",
    )
    audit(
        actor,
        (
            "Publication référentiel pédagogique"
            if entry.published
            else "Brouillon référentiel pédagogique"
        ),
        revision,
    )
    return view(revision, True)


def handle(r, p, id, s, d):
    admin = p != PUBLIC
    require(
        s.sms_verified
        and not s.owner.fixture
        and (
            (
                admin
                and s.role == "admin"
                and s.owner.roles == ["admin"]
                and r.headers.get("X-Mobile") != "1"
            )
            or (
                not admin
                and s.role in ("teacher", "parent")
                and set(s.owner.roles) <= {"teacher", "parent"}
            )
        ),
        "Accès au référentiel refusé.",
        403,
    )
    params = r.query_params
    if r.method == "POST":
        require(admin and not params)
        limit(f"curriculum-edit:{s.owner_id}", 30, 60)
        return save(s.owner, id, d)
    limit(f"curriculum:{s.owner_id}", 90, 60)
    allowed = {"page"} if id else {"page", "year", "kind", "q"}
    require(
        not d
        and set(params) <= allowed
        and all(len(params.getlist(k)) == 1 for k in params)
    )
    raw = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,6}", raw))
    rows = CurriculumRevision.objects.select_related("entry")
    if id:
        entry = one(CurriculumEntry.objects, pk=id)
        rows = rows.filter(entry=entry).order_by("-version")
    else:
        rows = rows.filter(version=F("entry__version")).order_by("-year", "title", "pk")
        if not admin:
            rows = rows.filter(
                Q(entry__kind="school")
                | Q(subject__active=True, subject__title=KT("details__subject")),
                published=True,
                entry__published=True,
                checked=True,
            )
        if "kind" in params:
            require(params["kind"] in KINDS)
            rows = rows.filter(entry__kind=params["kind"])
        if "year" in params:
            year(params["year"])
            rows = rows.filter(year=params["year"])
        if "q" in params:
            q = text(params["q"], 80)
            rows = rows.filter(
                Q(title__icontains=q)
                | Q(details__subject__icontains=q)
                | Q(details__grade__icontains=q)
                | Q(details__series__icontains=q)
                | Q(details__competency__icontains=q)
                | Q(details__cycle__icontains=q)
                | Q(details__locality__icontains=q)
            )
    page = Paginator(rows, 15).get_page(int(raw))
    subjects = []
    if admin:
        subjects = [
            v
            for v in Subject.objects.filter(active=True)
            .order_by("title")
            .values_list("title", flat=True)
            if v and v.isprintable() and not has_contact(v)
        ]
    return dict(
        page=page.number,
        pages=page.paginator.num_pages,
        subjects=subjects,
        items=[view(row, admin) for row in page.object_list],
    )
