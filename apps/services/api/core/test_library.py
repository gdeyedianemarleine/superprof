from django.test import TestCase, override_settings
from django.core.management import call_command
from .tests import api, login
from .models import Account, TeachingResource, Session
from .library import ROOT, KINDS


@override_settings(
    CACHES={"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
)
class LibraryTests(TestCase):
    def setUp(self):
        call_command("demo")
        self.teacher = login(1, "teacher")
        self.other = login(5, "teacher")
        self.parent = login(0, "parent")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.question = dict(
            prompt="Quelle valeur ?", choices=["Une", "Deux"], answer=0
        )
        self.payload = dict(
            kind="QCM",
            title="Titre privé",
            subject="Mathématiques",
            grade="3e",
            body="Énoncé privé",
            questions=[self.question],
            correction="Réponse privée",
        )

    def test_privacy_and_version(self):
        row = api(self.teacher, ROOT, self.payload)
        path = ROOT + "/" + row["id"]
        item = TeachingResource.objects.get()
        self.assertNotIn("Réponse privée", item.solution)
        self.assertNotIn("Titre privé", item.metadata)
        self.assertNotIn("Énoncé privé", item.statement)
        self.assertNotIn("answers", api(self.teacher, path))
        self.assertNotIn("correction", api(self.teacher, path))
        self.assertNotIn("answer", api(self.teacher, path)["questions"][0])
        self.assertEqual(api(self.teacher, path + "?answers=1")["answers"], [0])
        self.assertEqual(api(self.other, ROOT)["items"], [])
        api(self.other, path + "?answers=1", status=404)
        api(self.parent, ROOT, status=403)
        data = dict(self.payload, version=1, correction="Explication")
        api(self.other, path, data, 404, method="put")
        self.assertEqual(api(self.teacher, path, data, method="put")["version"], 2)
        api(self.teacher, path, data, 409, method="put")
        self.assertEqual(
            api(self.teacher, path + "?answers=1")["correction"], "Explication"
        )

    def test_formats(self):
        for kind in KINDS:
            api(
                self.teacher,
                ROOT,
                dict(
                    self.payload,
                    kind=kind,
                    questions=[self.question] if kind == "QCM" else [],
                ),
            )
        self.assertEqual(len(api(self.teacher, ROOT + "?kind=QCM")["items"]), 1)
        api(self.teacher, ROOT + "?kind=unknown", status=422)
        for change in [
            dict(answer=True),
            dict(answer=2),
            dict(choices=["A", "a "]),
            dict(prompt=" "),
            dict(choices=["A"]),
        ]:
            api(
                self.teacher,
                ROOT,
                dict(self.payload, questions=[self.question | change]),
                422,
            )
        for change in [
            dict(kind="Exercice"),
            dict(questions=[]),
            dict(owner=None),
            dict(body=" "),
        ]:
            api(self.teacher, ROOT, self.payload | change, 422)

    def test_offline_statement_only(self):
        from .models import Event

        row = api(self.teacher, ROOT, self.payload)
        url = ROOT + "/" + row["id"] + "?offline=1"
        api(self.parent, url, status=403)
        api(self.other, url, status=404)
        api(self.teacher, url + "&answers=1", status=422)
        api(self.teacher, url + "&offline=1", status=422)
        data = api(self.teacher, url)
        self.assertNotIn("answers", data)
        self.assertNotIn("correction", data)
        self.assertNotIn("answer", data["questions"][0])
        self.assertTrue(
            Event.objects.filter(
                action="Préparation d’un support hors connexion"
            ).exists()
        )
        for patch, code in (
            (dict(body="contact@exemple.ci"), 422),
            (dict(kind="Corrigé", questions=[]), 403),
            (
                dict(
                    questions=[self.question | dict(choices=["Une", "+2250700000000"])]
                ),
                422,
            ),
        ):
            doc = api(self.teacher, ROOT, self.payload | patch)
            api(self.teacher, ROOT + "/" + doc["id"] + "?offline=1", status=code)
