from unittest.mock import patch

from django.test import TransactionTestCase

from . import tests
from .common import open_box
from .incidents import ADMIN, MINE, COURSES, WARNING, OPERATIONS, SafetyIncident
from .models import Account, Booking, Event, Session


class Incidents(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.admin = tests.login(7, "admin")
        self.support = tests.login(3, "support")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.b = Booking.objects.get()
        self.data = dict(
            booking=str(self.b.pk),
            category="minor",
            detail="Signalement strictement privé",
        )
        self.admin_account = Account.objects.get(roles=["admin"])

    def create(self):
        result = tests.api(self.p, MINE, self.data)
        self.path = f"{ADMIN}/{result['id']}/action"
        return SafetyIncident.objects.get(pk=result["id"])

    def action(self, action, version, status=200):
        return tests.api(
            self.admin, self.path, dict(action=action, version=version), status
        )

    def test_minors_encrypted_and_hidden(self):
        self.assertEqual(tests.api(self.p, COURSES)["items"][0]["id"], str(self.b.pk))
        row = self.create()
        self.assertEqual(row.state, "urgent")
        self.assertNotIn(self.data["detail"], row.encrypted)
        self.assertEqual(open_box(row.encrypted)["detail"], self.data["detail"])
        self.assertTrue(
            Event.objects.filter(recipient=self.admin_account, resource=row.pk).exists()
        )
        self.assertFalse(
            Event.objects.filter(recipient=self.b.tutor, resource=row.pk).exists()
        )
        for actor in (self.teacher, self.other):
            self.assertEqual(tests.api(actor, MINE)["items"], [])
        for actor, route in (
            (self.admin, ADMIN),
            (self.p, MINE),
            (self.teacher, "bookings"),
            (self.teacher, "alerts"),
        ):
            result = str(tests.api(actor, route))
            self.assertNotIn(self.data["detail"], result)
            if actor == self.teacher:
                self.assertNotIn(str(row.pk), result)
        self.assertFalse(
            Event.objects.filter(action__contains=self.data["detail"]).exists()
        )
        tests.api(self.p, MINE, self.data, status=409)

    def test_access_and_version(self):
        tests.api(self.other, MINE, self.data, status=404)
        for actor in (self.p, self.teacher, self.support):
            tests.api(actor, ADMIN, status=403)
        self.create()
        self.action("read", 1, 403)
        self.action("claim", 1)
        self.action("claim", 1, 409)
        self.action("warn", 2, 409)
        self.action("resolve", 2, 409)
        self.assertEqual(self.action("read", 2)["detail"], self.data["detail"])
        self.assertTrue(
            Event.objects.filter(
                action=OPERATIONS["read"], actor=self.admin_account
            ).exists()
        )
        self.action("warn", 2)
        self.action("warn", 3, 409)
        self.assertEqual(
            Event.objects.filter(action=WARNING, recipient=self.b.tutor).count(), 1
        )
        self.action("resolve", 3)
        self.assertEqual(tests.api(self.p, MINE)["items"][0]["state"], "closed")
        self.action("read", 4, 409)
        self.assertEqual(tests.api(self.admin, ADMIN)["items"], [])

    def test_escalation_and_tutor_exclusion(self):
        row = tests.api(self.teacher, MINE, self.data | dict(category="conduct"))
        self.path = f"{ADMIN}/{row['id']}/action"
        self.action("claim", 1)
        self.action("read", 2)
        self.action("warn", 2, 409)
        self.action("refer", 2)
        self.assertEqual(tests.api(self.admin, ADMIN)["items"][0]["state"], "urgent")
        self.action("read", 3, 403)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ADMIN, status=403)

    def test_same_agent_must_read_again_after_reassignment(self):
        row = self.create()
        self.action("claim", 1)
        self.action("read", 2)
        self.action("refer", 2)
        self.action("claim", 3)
        for action in ("warn", "resolve", "dismiss"):
            with self.subTest(action=action):
                self.action(action, 4, 409)
        row.refresh_from_db()
        self.assertFalse(row.warned)
        self.assertEqual(row.state, "active")
        self.assertFalse(Event.objects.filter(action=WARNING).exists())
        self.action("read", 4)
        self.action("dismiss", 4)
        row.refresh_from_db()
        self.assertEqual(row.state, "closed")

    def test_untrusted_and_malformed(self):
        for patch in (
            dict(detail=""),
            dict(category="other"),
            dict(detail="x" * 1801),
            dict(extra=1),
        ):
            tests.api(self.p, MINE, self.data | patch, status=422)
        Account.objects.filter(pk=self.b.tutor_id).update(fixture=True)
        tests.api(self.p, MINE, self.data, status=404)
        self.assertFalse(SafetyIncident.objects.exists())
