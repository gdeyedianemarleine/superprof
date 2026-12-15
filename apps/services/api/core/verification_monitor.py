"""Contrôle des affectations. Aucune lecture des pièces ni décision de validation."""

import re
from uuid import UUID

from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q, Subquery
from .common import audit, limit, one, require
from .models import Account, Document, Event
from .public_text import display_public
from .verification import latest

ADMIN = "admin/verification-monitor"
MINE = "me/verification-monitor"
ASSIGN = ADMIN + "/<uuid:id>/assign"
ROUTES = {ADMIN: "GET", MINE: "GET", ASSIGN: "POST"}
PENDING = ("En vérification", "Nouvelle pièce en vérification")
CAUSES = (
    "Première affectation",
    "Indisponibilité",
    "Répartition de charge",
    "Conflit d’intérêts",
)
PAGE = 20


def _reviewers():
    return (
        Account.objects.filter(
            fixture=False,
            active=True,
            roles__contains=["verifier"],
            roles__contained_by=["support", "verifier"],
        )
        .exclude(restrictions__denied__contains=["applications"])
        .exclude(restrictions__denied__contains=["documents"])
    )


def _pending():
    return Account.objects.filter(
        fixture=False,
        active=True,
        roles__contains=["teacher"],
        roles__contained_by=["teacher", "parent"],
        approved=False,
        reason__in=PENDING,
    )


def _mine(owner):
    submitted = (
        Event.objects.filter(resource=owner.pk, action="Dossier transmis")
        .order_by("-created")
        .first()
    )
    decision = (
        Event.objects.filter(
            resource=owner.pk,
            action__in=["Validation", "Révocation", "Refus du dossier"],
        )
        .order_by("-created")
        .first()
    )
    state = (
        "approved"
        if owner.approved
        else (
            "pending"
            if owner.reason in PENDING
            else "rejected" if owner.reason else "draft"
        )
    )
    return dict(
        state=state,
        assigned=bool(
            owner.reviewer_id and _reviewers().filter(pk=owner.reviewer_id).exists()
        ),
        reason=display_public(owner.reason) if state == "rejected" else "",
        submitted=submitted.created if submitted else None,
        decided=(
            decision.created if decision and state in ("approved", "rejected") else None
        ),
        documents=[dict(kind=d.kind, created=d.created) for d in latest(owner)],
    )


def _list(query):
    page = query.get("page", "1")
    unassigned = query.get("unassigned", "0")
    require(
        set(query) <= {"page", "unassigned"}
        and all(len(query.getlist(k)) == 1 for k in query)
        and re.fullmatch("[1-9][0-9]{0,7}", page)
        and unassigned in ("0", "1")
    )
    reviewers = (
        _reviewers()
        .annotate(
            load=Count(
                "account",
                filter=Q(
                    account__active=True,
                    account__fixture=False,
                    account__approved=False,
                    account__roles__contains=["teacher"],
                    account__reason__in=PENDING,
                ),
            )
        )
        .order_by("load", "pk")
    )
    staff = [
        dict(id=a.pk, label=a.pk.hex[:8].upper(), load=a.load)
        for a in reviewers.only("id")
    ]
    people = {a["id"]: a["label"] for a in staff}
    documents = Document.objects.filter(owner_id=OuterRef("pk"))
    submitted = Event.objects.filter(
        resource=OuterRef("pk"), action="Dossier transmis"
    ).order_by("-created")
    rows = _pending().annotate(
        identity=Exists(documents.filter(kind="Identité")),
        diploma=Exists(documents.filter(kind="Diplôme")),
        submitted=Subquery(submitted.values("created")[:1]),
    )
    if unassigned == "1":
        rows = rows.exclude(reviewer_id__in=people.keys())
    rows = rows.order_by("submitted", "created", "pk").only(
        "id", "reviewer_id", "version"
    )
    total = rows.count()
    pages = max(1, (total + PAGE - 1) // PAGE)
    page = min(pages, int(page))
    offset = (page - 1) * PAGE
    return dict(
        page=page,
        pages=pages,
        total=total,
        staff=staff,
        causes=CAUSES,
        items=[
            dict(
                id=a.pk,
                label=a.pk.hex[:8].upper(),
                version=a.version,
                reviewer=a.reviewer_id if a.reviewer_id in people else None,
                identity=a.identity,
                diploma=a.diploma,
                submitted=a.submitted,
            )
            for a in rows[offset : offset + PAGE]
        ],
    )


@transaction.atomic
def handle(r, p, id, s, d):
    require(s.sms_verified and not s.owner.fixture, "Session vérifiée requise.", 403)
    limit(f"verification-monitor:{s.owner_id}", 90, 60)
    if p == MINE:
        require(s.role == "teacher", "Espace répétiteur uniquement.", 403)
        require(not d and not r.query_params)
        return _mine(s.owner)
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    if p == ADMIN:
        require(not d)
        return _list(r.query_params)
    require(
        not r.query_params
        and set(d) == {"reviewer", "version", "cause"}
        and type(d["version"]) is int
        and isinstance(d["reviewer"], str)
        and d["cause"] in CAUSES
    )
    key = UUID(d["reviewer"])
    # Même ordre que les décisions des vérificateurs et modifications des droits.
    reviewer = one(
        Account.objects.select_for_update(),
        pk=key,
        roles__contains=["verifier"],
        fixture=False,
    )
    require(
        key != id and _reviewers().filter(pk=key).exists(),
        "Ce vérificateur n’est plus habilité.",
        409,
    )
    owner = one(_pending().select_for_update(), pk=id)
    require(
        owner.version == d["version"] and owner.reviewer_id != key,
        "Affectation modifiée. Actualisez.",
        409,
    )
    owner.reviewer = reviewer
    owner.version += 1
    owner.save(update_fields=["reviewer", "version"])
    audit(s.owner, "Affectation de dossier · " + d["cause"], owner, reviewer)
    return dict(version=owner.version)
