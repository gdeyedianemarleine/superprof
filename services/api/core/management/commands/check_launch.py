"""Audit de mise en service sans envoi, paiement ni modification des comptes."""

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import connection
from django.core.cache import cache
from core.models import Account, ServiceZone, Subject, Session, SearchCoverage
from core.common import now, Failure
from core.monitoring import HEARTBEAT
from core import sms, material_scan


def clean_database():
    return not any(
        model.objects.filter(fixture=True).exists()
        for model in (Account, ServiceZone, SearchCoverage)
    )


class Command(BaseCommand):
    help = "Contrôler la séparation des données et les prérequis de lancement."

    def add_arguments(self, parser):
        parser.add_argument("--database-only", action="store_true")

    def handle(self, database_only=False, **kwargs):
        with connection.cursor() as cursor:
            cursor.execute("SELECT PostGIS_Version()")
            cursor.fetchone()
        if not clean_database():
            raise CommandError(
                "Base de recette détectée. Utilisez une base neuve et distincte. Aucune donnée effacée."
            )
        self.stdout.write("PostGIS accessible. Aucune donnée marquée comme fictive.")
        if database_only:
            return
        problems = []
        if not settings.PRODUCTION:
            problems.append("profil production")
        if not sms.gateway_configured():
            problems.append("passerelle SMS HTTPS")
        if not Subject.objects.filter(active=True).exists():
            problems.append("matières actives")
        for role in ("admin", "support", "verifier"):
            if not Account.objects.filter(
                active=True,
                fixture=False,
                roles__contains=[role],
                roles__contained_by=["admin", "support", "verifier"],
            ).exists():
                problems.append("compte interne " + role)
        if Session.objects.filter(expires__gt=now(), sms_verified=False).exists():
            problems.append("sessions sans preuve SMS à révoquer")
        try:
            if not cache.get(HEARTBEAT):
                problems.append("tâche périodique Celery")
        except Exception:
            problems.append("disponibilité Redis")
        try:
            material_scan.scan(b"MINPROF")
        except Failure:
            problems.append("service ClamAV")
        if problems:
            raise CommandError("Prérequis manquants · " + ", ".join(problems))
        self.stdout.write(
            "Contrôles internes réussis. Vérifier les livraisons SMS et les prestataires séparément."
        )
