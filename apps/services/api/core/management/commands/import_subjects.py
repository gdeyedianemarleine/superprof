"""Chargement explicite et non destructif du catalogue de matières."""

from pathlib import Path
from django.core.management.base import BaseCommand, CommandError

from core.common import Failure
from core.subjects import add_subjects

DEFAULT = Path(__file__).resolve().parents[2] / "subjects_ci.txt"


class Command(BaseCommand):
    help = "Ajouter les matières scolaires sans réactiver les entrées désactivées."

    def add_arguments(self, parser):
        parser.add_argument(
            "--file",
            type=Path,
            default=DEFAULT,
            help="Fichier UTF-8, une matière par ligne. Les lignes commençant par # sont ignorées.",
        )

    def handle(self, **options):
        try:
            raw = Path(options["file"]).read_text(encoding="utf-8-sig")
            names = [
                v
                for v in raw.splitlines()
                if v.strip() and not v.lstrip().startswith("#")
            ]
            if not names:
                raise CommandError("Aucune matière à importer.")
            added = add_subjects(names)
        except (OSError, UnicodeError) as exc:
            raise CommandError("Fichier UTF-8 illisible.") from exc
        except Failure as exc:
            raise CommandError("Import annulé. " + exc.message) from exc
        self.stdout.write(
            f"Matières créées · {len(added)}. Déjà présentes · {len(names)-len(added)}."
        )
