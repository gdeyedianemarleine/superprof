"""Proposer une candidature ou une révision privée, sans validation automatique."""

import re
from datetime import timedelta
from uuid import UUID

from django.db import transaction

from .applications import fields
from .common import audit, limit, now, one, require, seal
from .invite_models import TutorInvite
from .models import Account, ApplicationDraft, Session

ADMIN = "admin/tutor-invites"
MINE = "me/tutor-invites"
CANCEL = ADMIN + "/<uuid:id>/cancel"
REPLY = MINE + "/<uuid:id>/reply"
ROUTES = {ADMIN: "GET POST", MINE: "GET", CANCEL: "POST", REPLY: "POST"}
LANGUAGES = ("Français", "Anglais", "Français et anglais", "Dioula", "Baoulé", "Bété")
KINDS = ("join", "edit")


def state(row):
    return "expired" if row.state == "pending" and row.expires <= now() else row.state


def listing(actor, admin, params):
    require(set(params) <= {"page"} and len(params.getlist("page")) <= 1)
    page = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,7}", page))
    rows = TutorInvite.objects.filter(issuer__fixture=False, recipient__fixture=False)
    if not admin:
        rows = rows.filter(recipient=actor)
    pages = max(1, (rows.count() + 14) // 15)
    page = min(int(page), pages)
    return dict(
        page=page,
        pages=pages,
        languages=list(LANGUAGES),
        items=[
            dict(
                id=row.pk,
                kind=row.kind,
                language=row.language,
                state=state(row),
                expires=row.expires,
                version=row.version,
                account=row.recipient_id.hex[:10].upper() if admin else "",
            )
            for row in rows.order_by("-created", "pk")[(page - 1) * 15 : page * 15]
        ],
    )


def eligible(account, kind):
    require(
        account.active
        and not account.fixture
        and (
            (
                account.roles == ["parent"]
                and not account.approved
                and account.reviewer_id is None
            )
            if kind == "join"
            else (
                "teacher" in account.roles
                and set(account.roles) <= {"parent", "teacher"}
            )
        ),
        "Rôle incompatible ou compte indisponible.",
        409,
    )


def propose(actor, d):
    require(
        set(d) == {"reference", "kind", "language"}
        and d["kind"] in KINDS
        and d["language"] in LANGUAGES
    )
    ref = d["reference"]
    require(
        isinstance(ref, str) and re.fullmatch("[0-9a-fA-F]{8,32}", ref),
        "Référence de compte requise.",
    )
    accounts = Account.objects.filter(
        fixture=False,
        active=True,
        roles__contained_by=["teacher", "parent"],
        pk__range=(UUID(ref.ljust(32, "0")), UUID(ref.ljust(32, "f"))),
    )
    matches = list(accounts.select_for_update().order_by("pk")[:2])
    require(len(matches) == 1, "Référence introuvable ou ambiguë.", 404)
    owner = matches[0]
    eligible(owner, d["kind"])
    stamp = now()
    require(
        Session.objects.filter(
            owner=owner, role__in=owner.roles, sms_verified=True, expires__gt=stamp
        ).exists(),
        "Cette invitation nécessite une session active vérifiée par SMS.",
        422,
    )
    pending = TutorInvite.objects.filter(recipient=owner)
    pending.filter(state="pending", expires__lte=stamp).update(state="expired")
    require(
        not pending.filter(state="pending").exists()
        and not pending.filter(state="declined", expires__gt=stamp).exists(),
        "Une proposition est déjà en cours ou a été refusée récemment.",
        409,
    )
    entry = TutorInvite.objects.create(
        issuer=actor,
        recipient=owner,
        recipient_version=owner.version,
        kind=d["kind"],
        language=d["language"],
        expires=stamp + timedelta(days=7),
    )
    audit(actor, "Invitation répétiteur disponible", entry, owner)
    return dict(id=entry.pk, version=entry.version, state="pending")


def accept(actor, entry):
    require(
        actor.version == entry.recipient_version,
        "Compte modifié. Demandez une nouvelle invitation.",
        409,
    )
    eligible(actor, entry.kind)
    require(
        Account.objects.filter(
            pk=entry.issuer_id, roles=["admin"], active=True, fixture=False
        ).exists(),
        "Invitation indisponible.",
        409,
    )
    # Ne pas remplacer un brouillon existant, même si l'invitation le précède.
    draft = ApplicationDraft.objects.select_for_update().filter(owner=actor).first()
    require(
        not draft or not draft.payload,
        "Un brouillon est déjà présent. Finalisez-le avant toute nouvelle proposition.",
        409,
    )
    if entry.kind == "join":
        actor.roles = ["parent", "teacher"]
        actor.version += 1
        actor.save(update_fields=["roles", "version"])
        values = dict(name="", bio="", language=entry.language)
    else:
        values = fields(
            dict(name=actor.name, bio=actor.bio, language=entry.language), False
        )
    if draft is None:
        draft = ApplicationDraft(owner=actor)
    else:
        draft.version += 1
    draft.payload = seal(values)
    draft.save()


@transaction.atomic
def handle(r, p, id, s, d):
    actor = s.owner
    admin = p in (ADMIN, CANCEL)
    require(
        not actor.fixture
        and s.sms_verified
        and (
            (
                s.role == "admin"
                and actor.roles == ["admin"]
                and r.headers.get("X-Mobile") != "1"
            )
            if admin
            else (
                s.role in ("teacher", "parent")
                and set(actor.roles) <= {"parent", "teacher"}
            )
        ),
        "Accès interdit.",
        403,
    )
    limit(f"tutor-invites:{actor.pk}", 60, 60)
    if r.method == "GET":
        require(not d)
        return listing(actor, admin, r.query_params)
    require(not r.query_params)
    if p == ADMIN:
        limit(f"propose-tutor:{actor.pk}", 30, 3600)
        return propose(actor, d)
    require(
        set(d) == ({"version"} if admin else {"version", "accept"})
        and type(d["version"]) is int
        and (admin or type(d["accept"]) is bool)
    )
    invitations = TutorInvite.objects.filter(
        recipient__fixture=False, issuer__fixture=False
    )
    if not admin:
        actor = one(
            Account.objects.select_for_update(), pk=actor.pk, active=True, fixture=False
        )
        require(
            Session.objects.filter(
                pk=s.pk, owner=actor, sms_verified=True, expires__gt=now()
            ).exists(),
            "Reconnectez-vous.",
            401,
        )
        invitations = invitations.filter(recipient=actor)
    row = one(invitations.select_for_update(of=("self",)), pk=id)
    require(
        state(row) == "pending" and row.version == d["version"],
        "Invitation expirée ou déjà traitée.",
        409,
    )
    if admin:
        row.state = "cancelled"
    elif d["accept"]:
        accept(actor, row)
        row.state = "accepted"
    else:
        row.state = "declined"
    row.version += 1
    row.save(update_fields=["version", "state"])
    label = {
        "cancelled": "Invitation répétiteur retirée",
        "accepted": "Invitation répétiteur acceptée",
        "declined": "Invitation répétiteur refusée",
    }[row.state]
    audit(actor, label, row, row.recipient if admin else row.issuer)
    return dict(id=row.pk, version=row.version, state=row.state)
