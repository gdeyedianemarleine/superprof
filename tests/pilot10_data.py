"""Cas fictifs de test pour les parcours Web, uniquement sur une base jetable."""

from django.core.management import call_command
from django.db import connection, transaction
from core.models import Account, PrivacyRequest
from core.coverage_models import SearchCoverage
from core.common import now


@transaction.atomic
def prepare():
    if connection.settings_dict["NAME"] != "minprof_ui10" or Account.objects.exists():
        raise RuntimeError("Base de recette minprof_ui10 vide requise")
    call_command("demo")
    PrivacyRequest.objects.create(
        owner=Account.objects.get(fixture=True, name="Mariam K."),
        kind="export",
        state="Réponse transmise",
    )
    for subject, total, empty in [
        ("Physique-chimie", 18, 6),
        ("Mathématiques", 24, 4),
        ("Français", 12, 7),
    ]:
        SearchCoverage.objects.create(
            day=now().date(),
            fixture=True,
            area="Cocody",
            subject=subject,
            searches=total,
            empty=empty,
            eligible=True,
        )


prepare()
