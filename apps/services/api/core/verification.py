"""Pièces courantes et décision du vérificateur attribué au dossier."""

from .common import audit, clean, one, require
from .models import Account, Document, Event, Presence
from .applications import LIMITS
from .public_text import clean_public


def latest(owner):
    return (
        owner.document_set.order_by("kind", "-created", "-id")
        .distinct("kind")
        .only("id", "kind", "created")
    )


def review(actor, identifier, data):
    assigned = Account.objects.filter(
        reviewer=actor, roles__contains=["teacher"], fixture=actor.fixture
    ).exclude(pk=actor.pk)
    if identifier is None:
        # Une seule requête de métadonnées, sans charger les PDF.
        pieces = (
            Document.objects.filter(owner__in=assigned)
            .order_by("owner_id", "kind", "-created", "-id")
            .distinct("owner_id", "kind")
            .values("owner_id", "id", "kind", "created")
        )
        documents = {}
        for piece in pieces:
            documents.setdefault(piece.pop("owner_id"), []).append(piece)
        return [
            dict(
                id=u.pk,
                name=u.name,
                bio=u.bio,
                language=u.language,
                reason=u.reason,
                approved=u.approved,
                version=u.version,
                docs=documents.get(u.pk, []),
            )
            for u in assigned.order_by("approved", "name", "pk")
        ]
    owner = one(assigned.select_for_update(), pk=identifier)
    require(type(data.get("version")) is int and type(data.get("approve")) is bool)
    require(
        owner.version == data["version"], "Dossier modifié. Actualisez les pièces.", 409
    )
    reason = clean(data.get("reason"), 400)
    if data["approve"]:
        # Les dossiers transmis avant le contrôle des coordonnées restent à vérifier.
        for field, limit in LIMITS.items():
            clean_public(getattr(owner, field), limit)
        docs = {doc.kind: doc for doc in latest(owner)}
        checks = data.get("checks")
        require(
            set(docs) == {"Identité", "Diplôme"}
            and isinstance(checks, dict)
            and checks.get("profile") is True
            and checks.get("identity") == str(docs["Identité"].pk)
            and checks.get("diploma") == str(docs["Diplôme"].pk),
            "Contrôlez le profil et les deux justificatifs à jour.",
        )
        reads = Event.objects.filter(
            actor=actor,
            action="Lecture pièce",
            resource__in=[doc.pk for doc in docs.values()],
        )
        require(
            reads.values("resource").distinct().count() == 2,
            "Consultez les deux pièces avant de valider.",
        )
        for doc in docs.values():
            audit(actor, "Justificatif validé", doc)
        audit(actor, "Présentation contrôlée", owner)
    previous = owner.approved
    owner.approved = data["approve"]
    owner.reason = reason
    owner.version += 1
    owner.save(update_fields=["approved", "reason", "version"])
    if not owner.approved:
        Presence.objects.filter(tutor=owner).delete()
    audit(
        actor,
        (
            "Validation"
            if owner.approved
            else ("Révocation" if previous else "Refus du dossier")
        ),
        owner,
        owner,
    )
    return {}


def reassign_pending():
    """Reprendre les dossiers en attente lorsque le vérificateur perd ses droits."""
    from django.db.models import Q, F
    from django.db import transaction

    with transaction.atomic():
        rows = (
            Account.objects.select_for_update(of=("self",), skip_locked=True)
            .filter(
                active=True,
                approved=False,
                roles__contains=["teacher"],
                reason__in=["En vérification", "Nouvelle pièce en vérification"],
            )
            .filter(
                Q(reviewer__isnull=True)
                | Q(reviewer__active=False)
                | Q(reviewer__restrictions__denied__contains=["applications"])
                | Q(reviewer__restrictions__denied__contains=["documents"])
                | ~Q(reviewer__roles__contains=["verifier"])
                | ~Q(reviewer__fixture=F("fixture"))
                | Q(reviewer_id=F("pk"))
            )
            .order_by("pk")
        )
        for owner in rows:
            reviewer = (
                Account.objects.filter(
                    active=True,
                    fixture=owner.fixture,
                    roles__contains=["verifier"],
                    roles__contained_by=["admin", "verifier", "support"],
                )
                .exclude(restrictions__denied__contains=["applications"])
                .exclude(restrictions__denied__contains=["documents"])
                .exclude(pk=owner.pk)
                .order_by("id")
                .first()
            )
            if reviewer is None and owner.reviewer_id is None:
                continue
            owner.reviewer = reviewer
            owner.version += 1
            owner.save(update_fields=["version", "reviewer"])
            audit(None, "Dossier en attente de vérification", owner, reviewer)
