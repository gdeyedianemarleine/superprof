"""Demandes d’exercice des droits et sessions de l’utilisateur connecté."""

from . import sms
from .personal_export import personal_export
from .ticket_assignment import assigned, reassign, staff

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
    "me/privacy/<uuid:id>/export": "POST",
    "admin/privacy": "GET",
    "admin/privacy/<uuid:id>": "POST",
}


def assign_pending():
    return reassign(
        PrivacyRequest.objects.filter(state__in=["Reçue", "En cours"]),
        ("owner",),
        "Demande de confidentialité",
        permission="privacy",
    )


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
        cases = assigned(PrivacyRequest.objects.all(), owner, ("owner",)).order_by(
            "-created"
        )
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
    owner = one(Account.objects.select_for_update(), pk=s.owner_id, active=True)
    require(
        s.role in owner.roles
        and Session.objects.select_for_update()
        .filter(pk=s.pk, owner=owner, role=s.role, expires__gt=now())
        .exists(),
        "Reconnectez-vous.",
        401,
    )
    download = route.endswith("/export")
    if download or "request_id" in data:
        if download:
            require(set(data) == {"code"})
        else:
            require(route.endswith("/challenge") and data.get("kind") == "export")
        case = one(
            owner.privacy_requests.select_for_update(),
            pk=identifier if download else data["request_id"],
            kind="export",
        )
        require(case.state == "Réponse transmise", "Demande encore en cours.", 409)
        # Le code de dépôt ne permet jamais de récupérer la copie.
        key = f"privacy-copy:{s.pk}:{case.pk}:{case.version}:{digest(owner.phone)}"
        if not download:
            limit(f"rights:{owner.pk}", 4, 600)
            return sms.challenge(key, owner.phone, "Telechargement des donnees")
        limit("verify:" + key, 5, 300)
        sms.verify(key, data["code"])
        result = personal_export(owner)
        audit(owner, "Copie des données personnelles générée", case)
        return result
    kind = data["kind"]
    require(kind in ["export", "fermeture"])
    challenge = f"privacy:{s.id}:{kind}:{digest(owner.phone)}"
    if route.endswith("challenge"):
        limit(f"rights:{owner.pk}", 4, 600)
        purpose = "Export des donnees" if kind == "export" else "Fermeture du compte"
        return sms.challenge(challenge, owner.phone, purpose)
    limit("verify:" + challenge, 5, 300)
    sms.verify(challenge, data["code"])
    case = owner.privacy_requests.filter(
        kind=kind, state__in=["Reçue", "En cours"]
    ).first()
    if not case:
        agent = staff(owner.fixture, "privacy").exclude(pk=owner.pk).first()
        case = PrivacyRequest.objects.create(owner=owner, agent=agent, kind=kind)
        audit(owner, "Demande de confidentialité", case, agent)
    return dict(id=case.pk, state=case.state)
