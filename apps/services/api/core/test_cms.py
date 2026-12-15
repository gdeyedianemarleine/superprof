from django.test import Client, TransactionTestCase
from . import tests
from .tests import api
from .cms_models import CmsEntry, CmsRevision
from .models import Event


class CmsTests(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.fields = dict(
            title="Horaires", description="Pour les familles", body="Texte initial"
        )
        self.new = dict(self.fields, kind="faq", slug="")
        self.pk = api(self.admin, "admin/cms", self.new)["id"]
        self.url = "admin/cms/" + self.pk

    def test_publishing_keeps_drafts_private_and_supports_rollback(self):
        self.assertEqual(api(self.p, "cms")["items"], [])
        api(self.admin, self.url, dict(version=1, action="publish", number=1))
        self.assertEqual(
            api(self.p, "cms?kind=faq")["items"][0]["body"], "Texte initial"
        )
        api(
            self.admin,
            self.url,
            dict(self.fields, body="Correction", version=2, action="save"),
        )
        self.assertEqual(
            api(self.teacher, "cms?slug=horaires")["items"][0]["body"], "Texte initial"
        )
        self.assertEqual(len(api(self.admin, self.url)["items"]), 2)
        api(self.admin, self.url, dict(version=2, action="publish", number=2), 409)
        api(self.admin, self.url, dict(version=3, action="publish", number=2))
        self.assertEqual(api(self.p, "cms")["items"][0]["body"], "Correction")
        api(self.admin, self.url, dict(version=4, action="publish", number=1))
        self.assertEqual(api(self.p, "cms")["items"][0]["body"], "Texte initial")
        self.assertEqual(api(Client(), "public/cms")["items"], [])
        api(self.admin, self.url, dict(version=5, action="withdraw"))
        self.assertEqual(api(self.p, "cms")["items"], [])
        self.assertEqual(Event.objects.filter(resource=self.pk).count(), 6)

    def test_scopes_invalid_input_and_public_reader(self):
        api(self.p, self.url, status=403)
        api(self.teacher, self.url, dict(version=1, action="publish", number=1), 403)
        api(self.admin, "admin/cms", self.new, 409)
        api(self.admin, "admin/cms", self.new | {"body": "Contact +2250700000000"}, 422)
        api(self.admin, self.url, dict(version=1, action="publish", number=2), 422)
        api(self.p, "cms?kind=bad", status=422)
        api(self.p, "cms?page=0", status=422)
        entry = CmsEntry.objects.create(
            fixture=False, kind="faq", slug="important", latest=2, published=1
        )
        CmsRevision.objects.create(entry=entry, number=1, **self.fields)
        CmsRevision.objects.create(
            entry=entry, number=2, **(self.fields | {"body": "Privé"})
        )
        api(self.admin, "admin/cms/" + str(entry.pk), status=404)
        result = api(Client(), "public/cms?slug=important")["items"][0]
        self.assertEqual(result["body"], "Texte initial")
        self.assertNotIn("latest", result)
