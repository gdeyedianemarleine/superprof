"""Demandes d’exercice des droits et sessions de l’utilisateur connecté."""

import secrets
from django.core.cache import cache

from .models import Account, PrivacyRequest, Session
from .common import audit, clean, digest, limit, now, one, require

RETENTION = (
    "La fermeture est examinée par l’assistance. Les engagements en cours, "
    "les éléments nécessaires aux litiges et les écritures requises par la loi "
    "peuvent être conservés. Aucun effacement automatique à l’envoi de la demande."
)
ROUTES = {
    "me/sessions": "GET",
    "me/sessions/<uuid:id>": "DELETE",
    "me/privacy/challenge": "POST",
    "me/privacy": "GET POST",
    "admin/privacy": "GET",
    "admin/privacy/<uuid:id>": "POST",
}


def handle(r, route, identifier, s, data):
    owner = s.owner
    if route.startswith("me/sessions"):
        qs = Session.objects.filter(owner=owner, expires__gt=now()).order_by("-created")
        if r.method == "GET":
            return [
                dict(
                    id=x.pk,
                    role=x.role,
                    current=x.pk == s.pk,
                    created=x.created,
                    expires=x.expires,
                )
                for x in qs
                if not (owner.fixture and x.digest == digest("bot" + owner.phone[-1]))
            ]
        other = one(qs.select_for_update().exclude(pk=s.pk), pk=identifier)
        audit(owner, "Session révoquée", other)
        other.delete()
        return {}
    if route.startswith("admin/"):
        require(s.role == "support", "Rôle interdit.", 403)
        cases = PrivacyRequest.objects.filter(agent=owner).order_by("-created")
        if r.method == "GET":
            return list(
                cases.values("id", "kind", "created", "state", "version", "decision")
            )
        case = one(cases.select_for_update(), pk=identifier)
        require(
            case.version == data["version"] and case.state in ["Reçue", "En cours"],
            "Demande modifiée ou traitée.",
            409,
        )
        require(data["state"] in ["En cours", "Réponse transmise"])
        case.decision = clean(data["decision"], 500)
        case.state = data["state"]
        case.version += 1
        case.save()
        audit(owner, "Réponse à votre demande de confidentialité", case, case.owner)
        return dict(state=case.state)
    if r.method == "GET":
        return dict(
            retention=RETENTION,
            requests=list(
                owner.privacy_requests.order_by("-created").values(
                    "id", "kind", "created", "state", "decision"
                )
            ),
        )
    kind = data["kind"]
    require(kind in ["export", "fermeture"])
    challenge = f"privacy:{s.id}:{kind}"
    if route.endswith("challenge"):
        limit(f"rights:{owner.pk}", 4, 600)
        code = f"{secrets.randbelow(1000000):06}"
        cache.set(challenge, digest(code), 300)
        return {"localCode": code}
    limit("verify:" + challenge, 5, 300)
    require(
        cache.get(challenge) == digest(data["code"]) and cache.delete(challenge),
        "Code invalide ou expiré.",
    )
    Account.objects.select_for_update().get(pk=owner.pk)
    case = owner.privacy_requests.filter(
        kind=kind, state__in=["Reçue", "En cours"]
    ).first()
    if not case:
        agent = (
            Account.objects.filter(active=True, roles__contains=["support"])
            .exclude(pk=owner.pk)
            .first()
        )
        require(agent is not None, "Assistance indisponible. Réessayez plus tard.", 503)
        case = PrivacyRequest.objects.create(owner=owner, agent=agent, kind=kind)
        audit(owner, "Demande de confidentialité", case, agent)
    return dict(id=case.pk, state=case.state)
