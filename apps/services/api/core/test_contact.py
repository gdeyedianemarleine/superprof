from unittest.mock import patch

from django.core.cache import cache
from django.test import Client, TransactionTestCase, override_settings

from .cms_models import ContactRequest
from .models import Account, Event, Session
from .tests import api, login
from . import tests


@override_settings(
    CACHES={
        "default": {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "contact",
        }
    }
)
class ContactTests(TransactionTestCase):
    def setUp(self):
        cache.clear()
        self.public = Client()
        self.data = dict(
            email="a@example.org",
            subject="Cours",
            message="Quand réserver mon cours ?",
            consent=True,
        )

    def test_validation_limit_and_no_public_details(self):
        for invalid in (
            dict(consent=1),
            dict(email="invalide"),
            dict(subject=""),
            dict(message="court"),
            dict(subject="Aa\nBb"),
            dict(id=0),
        ):
            api(self.public, "public/contact", self.data | invalid, 422)
        self.assertFalse(ContactRequest.objects.exists())
        for _ in range(3):
            result = api(self.public, "public/contact", self.data)
            self.assertEqual(set(result), {"id"})
        api(self.public, "public/contact", self.data | {"email": "A@example.org"}, 429)
        api(self.public, "admin/contact/" + result["id"], status=401)
        self.assertEqual(ContactRequest.objects.count(), 3)
        for i in range(2):
            api(
                self.public,
                "public/contact",
                self.data | {"email": f"b{i}@example.org"},
            )
        api(self.public, "public/contact", self.data | {"email": "c@example.org"}, 429)

    @patch("core.urls.sms.gateway_configured", return_value=True)
    def test_contact_lifecycle(self, gateway):
        tests.Pilot.setUp(self)
        staff = login(7, "admin")
        identifier = api(self.public, "public/contact", self.data)["id"]
        route = "admin/contact/" + identifier
        api(self.p, route, status=403)
        api(self.teacher, "admin/contact", status=403)
        api(staff, route, status=403)
        Account.objects.filter(roles=["admin"]).update(fixture=False)
        Session.objects.filter(role="admin").update(sms_verified=True)
        self.assertNotIn(self.data["email"], ContactRequest.objects.get().payload)
        row = api(staff, "admin/contact?state=new")["items"][0]
        self.assertFalse(set(row) & set(self.data))
        self.assertEqual(api(staff, route)["message"], self.data["message"])
        api(staff, route, dict(state="closed", version=1), 422)
        api(staff, route, dict(state="active", version=1))
        api(staff, route, dict(state="closed", version=1), 409)
        api(staff, route, dict(state="closed", version=2))
        self.assertEqual(ContactRequest.objects.get().payload, "")
        self.assertNotIn("email", api(staff, route))
        self.assertEqual(api(staff, "admin/contact?state=new")["items"], [])
        self.assertEqual(Event.objects.filter(resource=identifier).count(), 3)
