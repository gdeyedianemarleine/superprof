import os
from unittest.mock import patch

from django.core.management import call_command
from django.test import TestCase, override_settings

from .tests import api, login
from .models import Account, Session, Event, InboxDelivery


@override_settings(
    CACHES={"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
)
class PlatformStatusTests(TestCase):
    path = "admin/platform-status"

    def setUp(self):
        call_command("demo")
        self.parent = login(0, "parent")
        self.admin = login(7, "admin")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))

    def test_restricted_to_staff_web(self):
        api(self.parent, self.path, status=403)
        api(self.admin, self.path + "?details=true", status=422)
        response = self.admin.get(
            "/api/v1/" + self.path, HTTP_X_MINPROF="1", HTTP_X_MOBILE="1"
        )
        self.assertEqual(response.status_code, 403)
        Session.objects.update(sms_verified=False)
        api(self.admin, self.path, status=403)

    def test_only_public_diagnostic_fields(self):
        with patch.dict(os.environ, JEKO_ENABLED="0"), patch(
            "core.email_verification.configuration",
            return_value=("private@example.invalid", {"password": "sensitive"}),
        ):
            data = api(self.admin, self.path)
        self.assertEqual(
            set(data), {"database", "updated", "configured", "attention", "environment"}
        )
        self.assertEqual(
            data["configured"], dict(sms=True, email=True, redis=False, jeko=False)
        )
        self.assertNotIn("sensitive", str(data))
        self.assertNotIn("private@example", str(data))
        db = data["database"]
        self.assertGreater(db["applied"], 0)
        self.assertEqual(db["pending"], 0)
        self.assertTrue(db["postgis"] and db["btreeGist"])
        self.assertGreaterEqual(db["latencyMs"], 0)
        self.assertEqual(set(data["attention"]), {"tickets", "payments", "unassigned", "inboxFailed"})

    def test_retry_is_controlled_and_private(self):
        user = Account.objects.filter(roles__contains=["parent"]).first()
        route = self.path + "/retry-inbox"
        event = Event.objects.create(recipient=user, action="Privé", resource=user.pk)
        item = InboxDelivery.objects.create(event=event, attempts=5)
        self.assertEqual(api(self.admin, self.path)["attention"]["inboxFailed"], 1)
        api(self.parent, route, {"confirm": True}, 403)
        api(self.admin, route, {"confirm": 1}, 422)
        api(self.admin, route, {"confirm": True, "recipient": str(user.pk)}, 422)
        self.assertEqual(api(self.admin, route, {"confirm": True}), {"queued": 1})
        self.assertEqual(api(self.admin, route, {"confirm": True}), {"queued": 0})
        item.refresh_from_db()
        self.assertIsNotNone(item.due)
        self.assertEqual(item.attempts, 0)
        self.assertEqual(Event.objects.filter(recipient=user, action="Privé").count(), 1)
        self.assertEqual(api(self.admin, self.path)["attention"]["inboxFailed"], 0)
