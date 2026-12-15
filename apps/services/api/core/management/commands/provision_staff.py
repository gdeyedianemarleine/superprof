"""Créer un compte interne dédié sans exposer le numéro dans les arguments."""

from getpass import getpass
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction, IntegrityError
from core.common import Failure, audit
from core.models import Account
from core.recovery import normalize
from core.sms import gateway_configured


class Command(BaseCommand):
    help = "Créer un nouveau compte interne habilité à se connecter par SMS."

    def add_arguments(self, parser):
        parser.add_argument("role", choices=("admin", "verifier", "support"))

    def handle(self, role, **options):
        if not gateway_configured():
            raise CommandError("Passerelle SMS requise pour un compte interne.")
        try:
            number = normalize(getpass("Numéro professionnel ivoirien : "))
            if number != normalize(getpass("Confirmez le numéro : ")):
                raise CommandError("Les numéros diffèrent.")
        except Failure:
            raise CommandError("Numéro ivoirien invalide.") from None
        try:
            with transaction.atomic():
                owner = Account.objects.create(
                    phone=number, roles=[role], name="Équipe MINPROF"
                )
                audit(None, "Création interne " + role, owner)
        except IntegrityError:
            raise CommandError(
                "Ce numéro est déjà utilisé. Aucun droit modifié."
            ) from None
        self.stdout.write("Compte interne créé · " + str(owner.pk))
