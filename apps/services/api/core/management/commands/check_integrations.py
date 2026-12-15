"""Diagnostic local des connecteurs, sans appel sortant ni lecture de clés à l’écran."""

import os
from django.conf import settings
from types import SimpleNamespace

from django.core.management.base import BaseCommand, CommandError

from core import email_verification, jeko, sms


class Command(BaseCommand):
    help = "Vérifie la configuration des contacts et paiements sans envoi."

    def handle(self, **options):
        problems = []
        gateway = sms.gateway_configured()
        if settings.TESTING and os.getenv("SMS_MODE", "simulation") == "simulation":
            phone = "simulation"
        elif gateway:
            phone = "passerelle HTTPS configurée"
        else:
            phone = "configuration incomplète"
            problems.append("SMS")
        self.stdout.write("Téléphone · " + phone)

        cfg = email_verification.configuration(SimpleNamespace(sms_verified=True))
        if cfg:
            email = (
                "capture locale"
                if cfg[1]["host"] in email_verification.LOCAL
                else "relais TLS configuré"
            )
        elif (
            os.getenv("MINPROF_SMTP_HOST")
            or os.getenv("MINPROF_SMTP_EXTERNAL") == "true"
        ):
            email = "configuration incomplète ou passerelle SMS indisponible"
            problems.append("SMTP")
        else:
            email = "désactivé"
        self.stdout.write("E-mail · " + email)

        if os.getenv("JEKO_ENABLED", "0") == "0":
            payment = "désactivé"
        elif jeko.configured() and gateway:
            methods = jeko.payment_methods()
            if methods:
                payment = "opérations réelles, moyens · " + ", ".join(methods)
            elif os.getenv("JEKO_PAYMENT_METHODS", "").strip():
                payment = "JEKO_PAYMENT_METHODS invalide, nouvelles demandes bloquées"
                problems.append("Jèko")
            else:
                payment = "nouvelles demandes suspendues, rapprochement maintenu"
        else:
            payment = "configuration incomplète ou passerelle SMS indisponible"
            problems.append("Jèko")
        self.stdout.write("Jèko · " + payment)
        self.stdout.write("Aucun appel réseau. La validité des accès reste à vérifier.")
        if problems:
            raise CommandError("Configuration à revoir pour " + ", ".join(problems))
