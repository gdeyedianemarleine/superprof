from datetime import datetime, timezone, timedelta
from unittest.mock import patch

from django.test import TransactionTestCase
from . import tests
from .demand_report import ROOT, forecast
from .models import Account, Booking, Session, Event


class DemandReportTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.admin = tests.login(7, "admin")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.stamp = datetime(2026, 1, 7, 8, tzinfo=timezone.utc)
        self.enterContext(patch("core.demand_report.now", return_value=self.stamp))

    def test_period_and_export(self):
        Booking.objects.update(created=self.stamp - timedelta(days=3), state="Terminée")
        result = tests.api(
            self.admin, ROOT + "?weeks=4&subject=Physique-chimie&export=csv"
        )
        self.assertEqual(len(result["items"]), 5)
        self.assertEqual(result["items"][-2]["week"], "2025-12-29")
        self.assertEqual(result["totals"]["finished"], 1)
        self.assertEqual(result["items"][-1]["total"], 0)
        self.assertIsNone(result["prediction"])
        self.assertEqual(len(result["csv"].splitlines()), 6)
        self.assertNotIn(Booking.objects.get().tutor.phone, str(result))
        self.assertTrue(
            Event.objects.filter(action="Export agrégé des demandes").exists()
        )
        Booking.objects.update(created=self.stamp)
        current = tests.api(self.admin, ROOT)
        self.assertNotIn("csv", current)
        self.assertEqual(current["totals"]["total"], 0)
        self.assertEqual(current["items"][-1]["total"], 1)
        Account.objects.filter(roles=["teacher"]).update(fixture=True)
        self.assertEqual(tests.api(self.admin, ROOT)["items"][-1]["total"], 0)

    def test_invalid_and_unauthorized(self):
        for query in (
            "weeks=5",
            "weeks=4&weeks=4",
            "subject=inconnue",
            "export=pdf",
            "phone=1",
        ):
            tests.api(self.admin, ROOT + "?" + query, status=422)
        for actor in (self.p, self.teacher):
            tests.api(actor, ROOT + "?export=csv", status=403)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ROOT, status=403)

    def test_minimum_history(self):
        self.assertEqual(forecast([3, 6, 7, 6], 5), dict(low=3, high=7, estimate=6))
        self.assertIsNone(forecast([1, 1, 2, 2], 5))
        self.assertIsNone(forecast([0, 10, 8, 7], 5))
        self.assertIsNone(forecast([5, 5, 5, 5], 4))
