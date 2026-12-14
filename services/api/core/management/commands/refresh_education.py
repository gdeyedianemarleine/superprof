from django.core.management.base import BaseCommand, CommandError

from core.education_data import refresh


class Command(BaseCommand):
    help = "Actualiser explicitement les deux séries nationales UNESCO via la Banque mondiale."

    def handle(self, **options):
        try:
            report = refresh()
        except Exception as exc:
            raise CommandError(
                f"Actualisation impossible ({type(exc).__name__}). Vérifiez le fournisseur et Redis."
            ) from exc
        for item in report["indicators"]:
            self.stdout.write(f"{item['code']} {item['year']} {item['value']:.2f} %")
