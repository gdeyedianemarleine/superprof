from django.core.management.base import BaseCommand, CommandError
from core.common import Failure
from core.payouts import confirm


class Command(BaseCommand):
    help = (
        "Vérifier et enregistrer une attestation signée de reversement déjà effectué."
    )

    def add_arguments(self, parser):
        parser.add_argument("proof")
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Contrôler la preuve sans enregistrer de reversement ni notifier le répétiteur.",
        )

    def handle(self, *args, **options):
        try:
            with open(options["proof"], "rb") as source:
                row = confirm(source.read(65537), dry_run=options["dry_run"])
        except OSError:
            raise CommandError("Lecture de l’attestation impossible.") from None
        except Failure as exc:
            raise CommandError(exc.message) from None
        if options["dry_run"]:
            if row is not None:
                return "Simulation réussie. Cette preuve a déjà été enregistrée."
            return "Simulation réussie. Aucune modification enregistrée."
        return "Attestation vérifiée et reversement enregistré."
