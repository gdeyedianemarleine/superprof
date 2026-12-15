from django.core.management.base import BaseCommand

from core.moderation import assign_pending


class Command(BaseCommand):
    help = "Attribue les dossiers de modération en attente à une assistance active."

    def handle(self, **options):
        self.stdout.write(f"Dossiers attribués · {assign_pending()}")
