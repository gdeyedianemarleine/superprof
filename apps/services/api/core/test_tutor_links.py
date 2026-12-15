from django.test import Client, TransactionTestCase

from . import tests
from .models import Account, Offer, Session
from .tutor_link_models import TutorLink


class PublicTutorLinks(TransactionTestCase):
    route = "me/tutor-link"

    def setUp(self):
        tests.Pilot.setUp(self)
        self.public = Client()
        self.tutor = Account.objects.get(phone="+2250700000001")
        self.tutor.fixture = False
        self.tutor.save()
        Session.objects.filter(owner=self.tutor).update(sms_verified=True)
        fields = tests.api(self.teacher, "me/professional")["fields"]
        self.fields = fields | dict(
            title="Sciences", presentation="Texte privé", methods="Révisions"
        )
        self.profile(True, 0)

    def profile(self, publish, version):
        tests.api(
            self.teacher,
            "me/professional",
            dict(fields=self.fields, published=publish, version=version),
            method="put",
        )

    def change(self, version, publish=True, status=200):
        return tests.api(
            self.teacher, self.route, dict(version=version, publish=publish), status
        )

    def test_publication_consent_and_replacement(self):
        tests.api(self.p, self.route, status=403)
        self.assertFalse(tests.api(self.teacher, self.route)["active"])
        self.assertFalse(TutorLink.objects.exists())
        key = self.change(0)["key"]
        self.assertNotIn(key, TutorLink.objects.get().encrypted)
        path = "public/tutor?key=" + key
        payload = tests.api(self.public, path)
        self.assertEqual(set(payload), {"items"})
        self.assertEqual(len(payload["items"]), 3)
        for item in payload["items"]:
            self.assertEqual(set(item), {"subject", "grade"})
            self.assertEqual(item["grade"], "3e")
        for value in [
            str(self.tutor.pk),
            self.tutor.name,
            self.tutor.phone,
            "Texte privé",
        ]:
            self.assertNotIn(value, str(payload))
        tests.api(self.public, path + "&key=" + key, status=422)
        tests.api(self.public, "public/tutor?key=bad", status=422)
        self.change(0, status=409)
        replacement = self.change(1)
        tests.api(self.public, path, status=404)
        self.assertNotEqual(key, replacement["key"])
        self.assertFalse(self.change(2, False)["active"])
        tests.api(self.public, "public/tutor?key=" + replacement["key"], status=404)

    def test_active_approved_and_published_only(self):
        path = "public/tutor?key=" + self.change(0)["key"]
        for field in ("active", "approved"):
            Account.objects.filter(pk=self.tutor.pk).update(**{field: False})
            tests.api(self.public, path, status=404)
            Account.objects.filter(pk=self.tutor.pk).update(**{field: True})
        self.profile(False, 1)
        self.profile(True, 2)
        tests.api(self.public, path, status=404)
        self.assertFalse(tests.api(self.teacher, self.route)["active"])
        Offer.objects.filter(tutor=self.tutor).update(grade=self.tutor.phone)
        self.change(2, status=409)
