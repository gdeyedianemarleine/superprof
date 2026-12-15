"""Brouillon privé, distinct du profil visible et du dossier transmis."""

from .common import audit, one, open_box, require, seal
from .models import Account, ApplicationDraft, Presence
from .public_text import clean_public

ROUTES = {"me/application-draft": "GET PUT", "tutors/applications": "POST"}
LIMITS = {"name": 40, "bio": 500, "language": 100}


def fields(data, final):
    result = {}
    for key, limit in LIMITS.items():
        value = data.get(key, "")
        require(
            isinstance(value, str)
            and len(value.strip()) <= limit
            and "\x00" not in value,
            "Champ invalide ou trop long.",
        )
        result[key] = value.strip()
        if final:
            require(result[key], "Complétez les trois rubriques avant transmission.")
            result[key] = clean_public(result[key], limit)
    return result


def handle(r, route, identifier, s, data):
    require(s.role == "teacher", "Rôle interdit.", 403)
    owner = s.owner
    if r.method != "GET":
        owner = one(
            Account.objects.select_for_update(),
            pk=owner.pk,
            active=True,
            roles__contains=["teacher"],
        )
    draft = ApplicationDraft.objects.filter(owner=owner).first()
    active = draft and draft.payload
    current = open_box(draft.payload) if active else dict.fromkeys(LIMITS, "")
    version = draft.version if active else 0
    if r.method == "GET":
        return dict(current, version=version)
    final = route == "tutors/applications"
    expected = data.get("draft_version", 0) if final else data["version"]
    require(type(expected) is int and expected >= 0, "Version invalide.")
    require(expected == version, "Brouillon modifié. Rechargez votre dossier.", 409)
    values = fields(data, final)
    if not final:
        require(
            all(key in data for key in LIMITS),
            "Transmettez les trois rubriques du brouillon.",
        )
        if active and current == values:
            return dict(values, version=version)
        if draft is None:
            draft = ApplicationDraft(owner=owner)
        else:
            draft.version += 1
        draft.payload = seal(values)
        draft.save()
        return dict(values, version=draft.version)
    require(
        not active or current == values,
        "Enregistrez les dernières modifications avant transmission.",
        409,
    )
    reviewer = (
        Account.objects.filter(
            roles__contains=["verifier"], active=True, fixture=owner.fixture
        )
        .exclude(restrictions__denied__contains=["applications"])
        .exclude(restrictions__denied__contains=["documents"])
        .exclude(pk=owner.pk)
        .first()
    )
    require(
        reviewer is not None, "Aucun vérificateur disponible. Réessayez plus tard.", 503
    )
    owner.name, owner.bio, owner.language = (
        values["name"],
        values["bio"],
        values["language"],
    )
    owner.approved = False
    owner.reason = "En vérification"
    owner.reviewer = reviewer
    owner.version += 1
    owner.save(update_fields=[*LIMITS, "approved", "reason", "reviewer", "version"])
    Presence.objects.filter(tutor=owner).delete()
    if active:
        # Conserver uniquement le compteur pour éviter de réutiliser une ancienne version.
        draft.payload = ""
        draft.save(update_fields=["payload"])
    audit(owner, "Dossier transmis", owner, reviewer)
    return {}
