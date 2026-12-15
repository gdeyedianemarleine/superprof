from django.core.management.base import BaseCommand, CommandError
from core.common import Failure
from core.plan_refunds import record_confirmation


class Command(BaseCommand):
    help = (
        "Vérifier et enregistrer une attestation signée de remboursement déjà effectué."
    )

    def add_arguments(self, parser):
        parser.add_argument("proof")

    def handle(self, *args, **options):
        try:
            with open(options["proof"], "rb") as source:
                record_confirmation(source.read(65537))
        except OSError:
            raise CommandError("Lecture de l’attestation impossible.") from None
        except Failure as exc:
            raise CommandError(exc.message) from None
        return "Attestation vérifiée et remboursement enregistré."
