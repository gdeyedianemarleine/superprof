"""A261. Les exceptions réduisent le périmètre du rôle sans jamais l'étendre."""

from django.conf import settings
from django.db import transaction

from .common import audit, clean, limit, now, one, require, seal
from .models import Account, Event, Session
from .permission_models import StaffRestrictions

ROUTES = {"admin/accounts/<uuid:id>/permissions": "GET POST"}
# Les contrôles d'affectation et de rôle de chaque gestionnaire restent obligatoires.
ACTIONS = {
    ("POST", "admin/tickets/<uuid:id>"): (
        "tickets",
        "support",
        "Traiter les tickets et les litiges",
    ),
    ("POST", "admin/privacy/<uuid:id>"): (
        "privacy",
        "support",
        "Répondre aux demandes de confidentialité",
    ),
    ("POST", "admin/messages/<uuid:id>"): (
        "messages",
        "support",
        "Modérer les messages signalés",
    ),
    ("POST", "admin/reviews/<uuid:id>"): (
        "reviews",
        "support",
        "Modérer les avis signalés",
    ),
    ("GET", "documents/<uuid:id>"): (
        "documents",
        "verifier",
        "Consulter les justificatifs",
    ),
    ("POST", "admin/applications/<uuid:id>/decision"): (
        "applications",
        "verifier",
        "Décider des candidatures",
    ),
}


def enforce(s, p, method):
    action = ACTIONS.get(("GET" if method == "HEAD" else method, p))
    if not action:
        return
    key, role, _ = action
    require(s.role == role, "Rôle interdit.", 403)
    # Même verrou que la modification des droits. Une session validée avant
    # sa révocation doit être contrôlée à nouveau après l'attente du verrou.
    actor = one(Account.objects.select_for_update(), pk=s.owner_id)
    require(
        actor.active
        and role in actor.roles
        and Session.objects.filter(
            owner=actor, role=role, pk=s.pk, expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    require(
        not StaffRestrictions.objects.filter(
            owner=actor, denied__contains=[key]
        ).exists(),
        "Cette action a été désactivée par l’administration.",
        403,
    )


@transaction.atomic
def handle(r, p, id, s, d):
    actor = s.owner
    require(
        s.role == "admin"
        and actor.roles == ["admin"]
        and actor.active
        and (not settings.EXTERNAL if actor.fixture else s.sms_verified)
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    limit(f"staff-rights:{actor.pk}", 90, 60)
    require(not r.query_params)
    agent = one(
        Account.objects.select_for_update()
        .filter(fixture=actor.fixture, roles__contained_by=["support", "verifier"])
        .exclude(roles=[]),
        pk=id,
    )
    capabilities = [
        dict(key=k, role=role, label=label)
        for k, role, label in ACTIONS.values()
        if role in agent.roles
    ]
    allowed = {c["key"] for c in capabilities}
    stored = set(
        StaffRestrictions.objects.filter(owner=agent)
        .values_list("denied", flat=True)
        .first()
        or []
    )
    if r.method == "GET":
        require(not d)
    else:
        require(set(d) == {"version", "denied", "reason"} and type(d["version"]) is int)
        require(
            agent.version == d["version"], "Droits modifiés. Actualisez la fiche.", 409
        )
        reason = clean(d["reason"], 300)
        require(
            len(reason) >= 10 and "\x00" not in reason,
            "Précisez le motif en 10 à 300 caractères.",
        )
        keys = d["denied"]
        require(
            isinstance(keys, list)
            and len(keys) <= len(allowed)
            and all(isinstance(k, str) and k in allowed for k in keys)
            and len(keys) == len(set(keys))
        )
        # Garder les restrictions latentes quand un second rôle est retiré.
        updated = (stored - allowed) | set(keys)
        if updated != stored:
            StaffRestrictions.objects.update_or_create(
                owner=agent, defaults={"denied": sorted(updated)}
            )
            agent.version += 1
            agent.save(update_fields=["version"])
            Session.objects.filter(owner=agent).delete()
            event = Event.objects.create(
                actor=actor, resource=agent.pk, action="Permissions modifiées"
            )
            audit(
                actor,
                "Motif permissions "
                + seal(
                    dict(
                        reason=reason,
                        version=agent.version,
                        before=sorted(stored),
                        after=sorted(updated),
                    )
                ),
                event,
            )
            stored = updated
    return dict(
        version=agent.version,
        roles=agent.roles,
        capabilities=capabilities,
        denied=sorted(stored & allowed),
    )
