"""Diagnostic agrégé et reprise explicite des échéances."""

import json

from django.core.cache import cache
from django.core.management.base import BaseCommand, CommandError

from core.common import now
from core.monitoring import RENEWAL_RUN
from core import renewal


class Command(BaseCommand):
    help = "Compter les échéances et contrôler le dernier passage du worker."

    def add_arguments(self, parser):
        parser.add_argument(
            "--apply",
            action="store_true",
            help="Traiter les échéances sans débit et sans modifier le signal du worker.",
        )

    def handle(self, *args, **options):
        if options["apply"]:
            report = renewal.process_due()
        else:
            due = renewal.due_policies(now()).count()
            try:
                report = cache.get(RENEWAL_RUN)
            except Exception:
                raise CommandError("Supervision Redis indisponible.") from None
            self.stdout.write(f"Échéances à traiter : {due}")
            if report is None:
                raise CommandError("Aucun bilan du worker depuis 12 minutes.")
        self.stdout.write(json.dumps(report, sort_keys=True))
        if report["failed"]:
            raise CommandError("Des renouvellements restent en erreur.")
