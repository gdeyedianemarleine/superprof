from io import StringIO
from unittest.mock import patch
from django.core.cache import cache
from django.core.management import call_command, CommandError
from django.test import TransactionTestCase, override_settings

from . import test_supervision as base, monitoring, tasks
from .models import Booking, Reminder, Search
from .common import mins, now


@override_settings(
    CACHES={
        "default": {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "supervision10",
        }
    }
)
class OperationsChecks(TransactionTestCase):
    request = base.Supervision.request
    connect = base.Supervision.connect
    quote_data = base.Supervision.quote_data
    reserve = base.Supervision.reserve

    def setUp(self):
        cache.clear()
        base.Supervision.setUp(self)
        self.admin = self.connect(7, "admin")

    def test_worker_and_stream(self):
        with self.assertRaisesMessage(CommandError, "worker"):
            call_command("check_services")
        tasks.cleanup()
        call_command("check_services", stdout=StringIO())
        with self.assertLogs("core.monitoring", level="ERROR"):
            monitoring.stream_failure()
        with self.assertRaisesMessage(CommandError, "stream"):
            call_command("check_services")
        self.assertEqual(
            self.request(self.admin, "admin/finance")["alerts"], ["stream"]
        )
        self.request(self.p, "admin/finance", status=403)

    def test_expiry_and_scope(self):
        self.reserve(planned=True)
        early = now() - mins(3)
        Booking.objects.update(deadline=early)
        b = Booking.objects.get()
        Reminder.objects.create(booking=b, recipient=b.tutor, due=early, label="Test")
        self.request(self.p, "searches", self.filters)
        Search.objects.update(expires=early)
        monitoring.heartbeat()
        self.assertEqual(monitoring.signals(False), [])
        self.assertEqual(monitoring.signals(True), ["bookings", "reminders", "expiry"])
        tasks.cleanup()
        self.assertEqual(monitoring.signals(), [])

    def test_rollback_cannot_report_success(self):
        with patch(
            "core.tasks.verification.reassign_pending", side_effect=RuntimeError
        ):
            with self.assertRaises(RuntimeError):
                tasks.cleanup()
        self.assertEqual(monitoring.signals(), ["worker"])

    def test_favorite_not_a_contact_grant(self):
        data = self.request(self.p, "searches", self.filters)
        row = data["items"][0]
        self.request(self.p, "me/favorites", dict(search=data["id"], offer=row["id"]))
        item = self.request(self.p, "me/favorites")["items"][0]
        self.assertEqual(item["tutor"], row["tutor"])
        self.assertFalse(
            set(item) & {"phone", "email", "point", "position", "distance", "presence"}
        )
        self.assertEqual(self.request(self.other, "me/favorites")["items"], [])
        self.assertEqual(self.request(self.admin, "admin/coverage")["items"], [])
