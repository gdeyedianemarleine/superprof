from unittest.mock import patch

from django.core.management import call_command
from django.test import TransactionTestCase

from . import tests
from .common import open_box
from .curriculum import ADMIN, PUBLIC, CurriculumRevision
from .models import Account, Session, Subject, Event


class CurriculumTests(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.admin = tests.login(7, "admin")
        self.p = tests.login(0, "parent")
        self.teacher = tests.login(1, "teacher")
        self.staff = tests.login(3, "support")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.details = dict(
            source="Référence documentaire",
            issuer="Émetteur",
            documentDate="2024-01-01",
            partner=False,
            locality="",
            cycle="Collège",
            grade="3e",
            series="",
            subject="Mathématiques",
            competency="Calcul",
            objective="Résoudre une équation",
            examDate="",
        )
        self.body = dict(
            kind="program",
            year="2024-2025",
            title="Programme",
            published=True,
            version=0,
            checked=True,
            agreement="",
            details=self.details,
        )

    def test_visibility_and_revisions(self):
        draft = tests.api(
            self.admin, ADMIN, self.body | dict(published=False, checked=False)
        )
        path = ADMIN + "/" + draft["id"]
        self.assertEqual(tests.api(self.p, PUBLIC)["items"], [])
        tests.api(self.admin, path, self.body | dict(version=1))
        tests.api(self.admin, path, self.body | dict(version=1), 409)
        self.assertEqual(
            len(tests.api(self.teacher, PUBLIC + "?q=calcul&year=2024-2025")["items"]),
            1,
        )
        Subject.objects.filter(title="Mathématiques").update(active=False)
        self.assertEqual(tests.api(self.p, PUBLIC)["items"], [])
        tests.api(self.admin, path, dict(withdraw=True, version=2))
        Subject.objects.filter(title="Mathématiques").update(active=True)
        self.assertEqual(tests.api(self.p, PUBLIC)["items"], [])
        self.assertEqual(
            [x["version"] for x in tests.api(self.admin, path)["items"]], [3, 2, 1]
        )
        self.assertTrue(
            Event.objects.filter(action="Retrait référentiel pédagogique").exists()
        )

    def test_invalid_sources_and_scope(self):
        for actor in (self.p, self.teacher, self.staff):
            tests.api(actor, ADMIN, status=403)
            tests.api(actor, ADMIN, self.body, status=403)
        for fields in (
            dict(checked=False),
            dict(year="2024-2026"),
            dict(title="0700000000"),
        ):
            tests.api(self.admin, ADMIN, self.body | fields, 422)
        for change in (
            dict(source=""),
            dict(issuer=""),
            dict(grade=""),
            dict(documentDate="2999-01-01"),
        ):
            tests.api(
                self.admin, ADMIN, self.body | dict(details=self.details | change), 422
            )
        self.assertFalse(CurriculumRevision.objects.exists())
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ADMIN, status=403)

    def test_partner_requires_proof_and_remains_private(self):
        details = self.details | dict(
            locality="Abidjan",
            cycle="",
            grade="",
            subject="",
            competency="",
            objective="",
            partner=True,
        )
        entry = self.body | dict(kind="school", details=details)
        tests.api(self.admin, ADMIN, entry, 422)
        created = tests.api(self.admin, ADMIN, entry | dict(agreement="PRIVE-2024"))
        self.assertNotIn("PRIVE-2024", str(created))
        self.assertEqual(
            open_box(CurriculumRevision.objects.get().agreement)["reference"],
            "PRIVE-2024",
        )
        item = tests.api(self.p, PUBLIC + "?kind=school")["items"][0]
        self.assertTrue(item["details"]["partner"])
        self.assertNotIn("agreement", str(item))
        self.assertNotIn("PRIVE-2024", str(item))

    def test_exam_bounds_and_duplicate(self):
        item = self.body | dict(kind="exam")
        tests.api(
            self.admin,
            ADMIN,
            item | dict(details=self.details | dict(examDate="2028-04-01")),
            422,
        )
        valid = item | dict(details=self.details | dict(examDate="2025-04-01"))
        tests.api(self.admin, ADMIN, valid)
        tests.api(self.admin, ADMIN, valid, 409)
        self.assertEqual(
            tests.api(self.p, PUBLIC + "?kind=exam")["items"][0]["details"]["examDate"],
            "2025-04-01",
        )
