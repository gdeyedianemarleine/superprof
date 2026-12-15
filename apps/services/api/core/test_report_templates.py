from unittest.mock import patch

from django.core.management import call_command
from django.test import TransactionTestCase

from .models import Account, Event, Session
from .report_templates import ADMIN, TEACHER, FIELDS
from .template_models import TemplateRevision
from .tests import api, login


class TemplateTests(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.admin = login(7, "admin")
        self.parent = login(0, "parent")
        self.teacher = login(1, "teacher")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.form = dict(
            title="Bilan en primaire",
            published=False,
            version=0,
            prompts={
                key: f"Que retenir du cours pour la rubrique {key} ?" for key in FIELDS
            },
        )

    def test_release_history_and_conflict(self):
        row = api(self.admin, ADMIN, self.form)
        url = ADMIN + "/" + row["id"]
        self.assertEqual(api(self.teacher, TEACHER)["items"], [])
        next_form = self.form | dict(version=1, published=True, title="Calcul")
        published = api(self.admin, url, next_form)
        self.assertEqual(api(self.teacher, TEACHER)["items"], [published])
        api(self.admin, url, next_form, status=409)
        api(self.admin, url, next_form | dict(version=2, published=False))
        self.assertEqual(api(self.teacher, TEACHER)["items"], [])
        self.assertEqual(
            [x["version"] for x in api(self.admin, url)["items"]], [3, 2, 1]
        )
        self.assertEqual(len(api(self.admin, ADMIN)["items"]), 1)
        self.assertTrue(
            Event.objects.filter(action="Publication du modèle de bilan").exists()
        )

    def test_validation(self):
        for invalid in (
            dict(title="   "),
            dict(version=True),
            dict(version=1),
            dict(prompts={}),
            dict(published=1),
            dict(prompts=self.form["prompts"] | dict(suite="contact@exemple.ci")),
            dict(prompts=self.form["prompts"] | dict(acquis="a" * 181)),
            dict(prompts=self.form["prompts"] | dict(durée="90")),
        ):
            api(self.admin, ADMIN, self.form | invalid, status=422)
        self.assertEqual(TemplateRevision.objects.count(), 0)
        api(self.admin, ADMIN, self.form)
        api(self.admin, ADMIN, self.form, status=409)
        self.assertEqual(TemplateRevision.objects.count(), 1)
        api(self.admin, ADMIN + "?page=1&page=1", status=422)

    def test_restrictions(self):
        api(self.teacher, ADMIN, self.form, status=403)
        api(self.parent, TEACHER, status=403)
        api(self.parent, ADMIN, status=403)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        api(self.admin, ADMIN, status=403)
        Account.objects.filter(roles=["teacher"]).update(approved=False)
        api(self.teacher, TEACHER, status=403)
