from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory

from django.core.management import call_command, CommandError
from django.test import TestCase

from .models import Account, Subject, Offer, Event
from .tests import api, login


class SchoolCatalogue(TestCase):
    def test_import_preserves_inactive_and_creates_no_users_or_prices(self):
        call_command("import_subjects", stdout=StringIO())
        self.assertEqual(Subject.objects.count(), 13)
        Subject.objects.filter(title="Français").update(active=False)
        call_command("import_subjects", stdout=StringIO())
        self.assertEqual(Subject.objects.count(), 13)
        self.assertFalse(Subject.objects.get(title="Français").active)
        self.assertFalse(Account.objects.exists())
        self.assertFalse(Offer.objects.exists())

    def test_custom_file_is_atomic(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "matieres.txt"
            path.write_text("Géographie\n+2250700000000", encoding="utf8")
            with self.assertRaises(CommandError):
                call_command("import_subjects", file=path, stdout=StringIO())
            self.assertFalse(Subject.objects.exists())
            path.write_text("# Liste\nGéographie\ngeographie", encoding="utf-8-sig")
            call_command("import_subjects", file=path, stdout=StringIO())
            self.assertEqual(Subject.objects.get().title, "Géographie")

    def test_admin_creation_and_validation(self):
        call_command("demo")
        parent = login(0, "parent")
        admin = login(7, "admin")
        route = "admin/subjects"
        payload = dict(title=" Histoire-géographie ")
        api(parent, route, payload, 403)
        for body in [
            dict(title=""),
            dict(title="contact@example.org"),
            payload | dict(active=False),
            dict(title="x" * 81),
        ]:
            api(admin, route, body, 422)
        subject = api(admin, route, payload)
        self.assertTrue(subject["active"])
        self.assertIn("Histoire-géographie", api(parent, "me")["subjects"])
        api(admin, route, dict(title="HISTOIRE GEOGRAPHIE"), 409)
        self.assertEqual(Event.objects.filter(action="Matière créée").count(), 1)
