"""Objectif du devis et défi facultatif à sept jours de la validation."""

from datetime import timedelta

from .common import clean, now, one, require
from .models import Child, Reminder

LABEL = "Suivi facultatif disponible"
LEVELS = ("seul", "avec_indice", "a_reprendre", "non_observe")


def prepare_quote(q, d):
    objective = d.get("objective", "")
    require(
        isinstance(objective, str) and len(objective.strip()) <= 160,
        "Objectif limité à 160 caractères.",
    )
    q.objective = objective.strip()
    if d.get("child") is None:
        require(not q.objective, "Choisissez un enfant pour cet objectif.")
        return
    q.learner = one(
        Child.objects, pk=d["child"], owner=q.parent, grade=q.filters["grade"]
    )


def validate_learner(q, child):
    require(
        q.learner_id is None or q.learner_id == child.pk,
        "Le devis concerne un autre enfant. Demandez un nouveau devis.",
        409,
    )


def learning_summary(b, parent=False):
    # Pas de texte libre du foyer pour les destinataires d'une simple demande.
    permitted = parent or b.state in (
        "Confirmée",
        "En route",
        "Sur place",
        "En cours",
        "À valider",
        "Terminée",
    )
    return dict(
        objective=b.quote.objective if permitted else "",
        observation=b.observation,
        exercise=b.exercise,
        correction=b.correction,
        followup_at=b.followup_at.isoformat() if b.followup_at else None,
        reminder=b.followup_reminder,
        result=b.followup_result,
    )


def save_observation(b, d):
    if all(d.get(k, "") == "" for k in ("observation", "exercise", "correction")):
        return
    require(d.get("observation") in LEVELS, "Précisez l’autonomie observée.")
    b.observation = d["observation"]
    b.exercise = clean(d.get("exercise"), 400)
    b.correction = clean(d.get("correction"), 400)


def schedule_followup(b, d=None):
    consent = d.get("reminder", False) if d is not None else b.followup_reminder
    require(
        isinstance(consent, bool) and (not consent or b.exercise),
        "Rappel possible uniquement avec un exercice.",
    )
    if not b.exercise:
        return
    b.followup_at = b.closed + timedelta(days=7)
    b.followup_reminder = consent
    if consent:
        Reminder.objects.get_or_create(
            booking=b, recipient=b.quote.parent, due=b.followup_at, label=LABEL
        )


def record_followup(b, d):
    t = now()
    require(
        b.state == "Terminée" and b.followup_at and t >= b.followup_at,
        "Le suivi sera disponible sept jours après validation du bilan.",
        409,
    )
    require(not b.followup_result, "Retour déjà enregistré.", 409)
    require(d.get("result") in LEVELS, "Précisez le résultat observé.")
    b.followup_result = d["result"]
    b.followup_recorded = t
