"""Contrôle sans écriture destiné aux sondes et à l'exploitation."""

from django.core.management.base import BaseCommand, CommandError
from core.monitoring import signals


class Command(BaseCommand):
    help = "Vérifier la purge, les rappels et les incidents récents du flux de recherche."

    def handle(self, **options):
        alerts = signals()
        if alerts:
            raise CommandError("MINPROF · " + ", ".join(alerts))
        self.stdout.write("MINPROF · aucun retard ni incident détecté")
