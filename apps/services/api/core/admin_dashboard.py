"""Administration des comptes, sans exposition de leur identité civile."""

import re
from uuid import UUID

from django.conf import settings
from django.core.management import call_command
from django.db import transaction
from django.db.models import Count, Q

from .common import audit, clean, digest, limit, now, one, require, seal
from .lessons import BEFORE, CHECK, OPEN, RUN
from .operations import OPERATIONS
from .models import Account, Booking, Event, Session

ROUTES = {
    "admin/accounts": "GET",
    "admin/accounts/<uuid:id>/sessions": "GET",
    "admin/accounts/<uuid:id>/history": "GET",
    "admin/accounts/<uuid:id>/actions": "POST",
}
STAFF = {"support", "verifier"}
ROLES = STAFF | {"parent", "teacher"}
PAGE_SIZE = 20
LABELS = {
    "suspend": "Compte suspendu",
    "reactivate": "Compte réactivé",
    "revoke_one": "Session individuelle révoquée",
    "revoke": "Sessions révoquées",
}


def _sessions(account):
    return Session.objects.filter(owner=account, expires__gt=now()).order_by(
        "-created", "-id"
    )


def _reference(session):
    return digest(f"session-review/{session.owner_id}/{session.pk}")


def _visible(actor):
    return Account.objects.filter(fixture=actor.fixture).exclude(
        Q(pk=actor.pk) | Q(roles__contains=["admin"])
    )


def _row(account, sessions):
    return dict(
        id=str(account.pk),
        version=account.version,
        active=account.active,
        approved=account.approved,
        roles=account.roles,
        fixture=account.fixture,
        sessions=sessions,
    )


def _listing(actor, params):
    require(set(params) <= {"page", "role", "status", "q", "scope"})
    require(all(len(params.getlist(key)) == 1 for key in params))
    page = params.get("page", "1")
    require(re.fullmatch(r"[1-9][0-9]{0,7}", page), "Page invalide.")
    page = int(page)
    accounts = _visible(actor)
    if "scope" in params:
        scopes = {
            "staff": Q(roles__contained_by=sorted(STAFF)) & ~Q(roles=[]),
            "dual": Q(roles__contains=sorted(STAFF)),
            "approved": Q(roles__contains=["teacher"], approved=True),
            "applications": Q(
                roles__contains=["teacher"],
                approved=False,
                reason__in=["En vérification", "Nouvelle pièce en vérification"],
            ),
        }
        require(params["scope"] in scopes, "Périmètre inconnu.")
        accounts = accounts.filter(scopes[params["scope"]])
    if role := params.get("role"):
        require(role in ROLES, "Rôle inconnu.")
        accounts = accounts.filter(roles__contains=[role])
    if status := params.get("status"):
        require(status in {"active", "suspended"}, "État inconnu.")
        accounts = accounts.filter(active=status == "active")
    if prefix := params.get("q"):
        prefix = prefix.lower()
        if len(prefix) == 36 and str(UUID(prefix)) == prefix:
            prefix = UUID(prefix).hex
        require(re.fullmatch("[0-9a-f]{4,32}", prefix), "Référence de compte invalide.")
        # Utiliser l'index UUID sans convertir tous les identifiants en texte.
        accounts = accounts.filter(
            pk__range=(UUID(prefix.ljust(32, "0")), UUID(prefix.ljust(32, "f")))
        )
    total = accounts.count()
    pages = max(1, (total + PAGE_SIZE - 1) // PAGE_SIZE)
    page = min(page, pages)
    start = (page - 1) * PAGE_SIZE
    rows = list(
        accounts.only(
            "id", "version", "roles", "approved", "fixture", "active"
        ).order_by("-created", "-id")[start : start + PAGE_SIZE]
    )
    counts = dict(
        Session.objects.filter(owner__in=rows, expires__gt=now())
        .values("owner_id")
        .annotate(n=Count("pk"))
        .values_list("owner_id", "n")
    )
    return dict(
        page=page,
        pages=pages,
        total=total,
        items=[_row(a, counts.get(a.pk, 0)) for a in rows],
    )


def _change_role(account, action, role):
    require(role in STAFF, "Rôle non attribuable.", 403)
    require(
        account.roles and set(account.roles) <= STAFF,
        "Un compte interne dédié est nécessaire.",
        403,
    )
    if action == "grant":
        require(
            account.active and role not in account.roles, "Attribution impossible.", 409
        )
        account.roles.append(role)
        return f"Rôle {role} attribué"
    require(
        role in account.roles and set(account.roles) - {role},
        "Conservez un rôle interne.",
        409,
    )
    account.roles.remove(role)
    return f"Rôle {role} retiré"


def _suspend(account):
    require(account.active, "Compte déjà suspendu.", 409)
    # La procédure existante traite aussi les créneaux, les rendez-vous
    # et les signalements. Refuser une séance mêlant test et données réelles.
    bookings = (
        Booking.objects.filter(
            Q(tutor=account) | Q(quote__parent=account),
            state__in=OPEN + BEFORE + [RUN, CHECK],
        )
        .select_for_update(of=("self",))
        .order_by("pk")
    )
    for teacher_demo, parent_demo in bookings.values_list(
        "tutor__fixture", "quote__parent__fixture"
    ):
        require(teacher_demo == parent_demo, "Périmètre incompatible.", 409)
    call_command("suspend", str(account.pk))
    account.active = False


@transaction.atomic
def handle(r, p, id, s, d):
    actor = s.owner
    require(
        s.role == "admin"
        and actor.active
        and actor.roles == ["admin"]
        and (not settings.EXTERNAL if actor.fixture else s.sms_verified),
        "Administration interdite.",
        403,
    )
    if p == "admin/accounts/<uuid:id>/sessions":
        limit(f"account-sessions:{actor.pk}", 90, 60)
        require(not r.query_params and not d)
        target = one(_visible(actor), pk=id)
        rows = list(_sessions(target)[:51])
        return dict(
            more=len(rows) > 50,
            items=[
                dict(
                    reference=_reference(row),
                    role=row.role,
                    created=row.created,
                    expires=row.expires,
                )
                for row in rows[:50]
            ],
        )
    if p == "admin/accounts/<uuid:id>/history":
        limit(f"account-history:{actor.pk}", 120, 60)
        target = one(_visible(actor), pk=id)
        labels = (
            set(LABELS.values())
            | {"Permissions modifiées"}
            | {
                f"Rôle {role} {verb}"
                for role in STAFF
                for verb in ("attribué", "retiré")
            }
        )
        events = (
            Event.objects.filter(
                resource=target.pk,
                actor__fixture=actor.fixture,
                actor__roles=["admin"],
                action__in=labels,
            )
            .order_by("-created", "-id")
            .values_list("created", "actor_id", "action")[:20]
        )
        return [
            dict(
                created=t,
                agent=f"Administration · {uid.hex[:8]}",
                operation=OPERATIONS[action],
            )
            for t, uid, action in events
        ]
    if p == "admin/accounts":
        limit(f"account-list:{actor.pk}", 120, 60)
        return _listing(actor, r.query_params)

    limit(f"account-action:{actor.pk}", 40, 60)
    action = d.get("action")
    require(isinstance(action, str))
    single = action == "revoke_one"
    role_action = action in ("grant", "remove")
    require(role_action or action in LABELS, "Action inconnue.")
    require(
        set(d)
        == {"version", "action", "reason"}
        | ({"role"} if role_action else {"session"} if single else set())
    )
    require(type(d["version"]) is int)
    reason = clean(d["reason"], 300)
    require(
        len(reason) >= 10 and "\x00" not in reason,
        "Précisez le motif en 10 à 300 caractères.",
    )
    account = one(_visible(actor).select_for_update(), pk=id)
    require(
        account.version == d["version"], "Compte modifié. Actualisez la liste.", 409
    )
    if role_action:
        label = _change_role(account, action, d["role"])
    else:
        label = LABELS[action]
        if action == "suspend":
            _suspend(account)
        elif action == "reactivate":
            require(not account.active, "Compte déjà actif.", 409)
            account.active = True
    if single:
        require(
            isinstance(d["session"], str) and re.fullmatch("[0-9a-f]{64}", d["session"])
        )
        target = next(
            (
                row
                for row in _sessions(account).select_for_update()[:50]
                if _reference(row) == d["session"]
            ),
            None,
        )
        require(
            target is not None,
            "Session terminée ou introuvable. Actualisez la liste.",
            409,
        )
        target.delete()
    else:
        Session.objects.filter(owner=account).delete()
    account.version += 1
    account.save(update_fields=["active", "roles", "version"])
    # Seul le libellé normalisé apparaît dans le journal. La justification
    # chiffrée référence cet événement et ne figure jamais dans les alertes.
    event = Event.objects.create(actor=actor, resource=account.pk, action=label)
    audit(
        actor,
        "Motif compte "
        + seal(
            dict(
                reason=reason,
                version=account.version,
                **({"session": d["session"]} if single else {}),
            )
        ),
        event,
    )
    return _row(account, _sessions(account).count() if single else 0)
