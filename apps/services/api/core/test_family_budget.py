from unittest.mock import patch
from django.test import TransactionTestCase, override_settings
from . import tests, test_settlements
from .common import now
from .models import Event, Session, Account, FamilyBudget


@override_settings(
    CACHES={"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
)
class BudgetFlows(TransactionTestCase):
    """P140, P145–P149. Verified amounts, scope and alert deduplication."""

    reserve = tests.Pilot.reserve

    def setUp(self):
        test_settlements.SettlementFlows.setUp(self)
        self.url = "me/budget?month=" + now().strftime("%Y-%m")
        self.data = dict(amount=5000, version=0, alert=True)

    def test_totals_and_scope(self):
        result = tests.api(self.p, self.url)
        self.assertEqual(result["net"], 5000)
        self.assertEqual(result["learners"][0]["amount"], 5000)
        self.assertEqual(result["subjects"][0]["name"], "Physique-chimie")
        self.assertTrue(result["items"][0]["receipt"])
        self.assertNotIn(self.owner.phone, str(result))
        tests.api(self.teacher, self.url, status=403)
        other = Account.objects.get(phone="+2250700000004")
        Account.objects.filter(pk=other.pk).update(fixture=False)
        Session.objects.filter(owner=other).update(sms_verified=True)
        self.assertEqual(tests.api(self.other, self.url)["count"], 0)
        Event.objects.filter(action=self.b.payment).delete()
        self.assertEqual(tests.api(self.p, self.url)["net"], 0)

    def test_version_and_alert_once(self):
        tests.api(self.p, self.url, dict(self.data, amount=-1), 422, method="put")
        tests.api(self.p, "me/budget?month=2026-13", status=422)
        row = tests.api(self.p, self.url, dict(self.data, alert=False), method="put")
        self.assertFalse(row["notified"])
        tests.api(self.p, self.url, self.data, 409, method="put")
        for version in (1, 2):
            row = tests.api(
                self.p, self.url, dict(self.data, version=version), method="put"
            )
            self.assertTrue(row["notified"])
        alerts = Event.objects.filter(action__startswith="Budget familial atteint")
        self.assertEqual(alerts.get().recipient, self.owner)
        self.assertEqual(FamilyBudget.objects.count(), 1)

    def test_failed_alert_does_not_erase_budget(self):
        with self.assertLogs("core.family_budget", level="ERROR"), patch(
            "core.family_budget.audit", side_effect=[None, RuntimeError()]
        ):
            row = tests.api(self.p, self.url, self.data, method="put")
        self.assertFalse(row["notified"])
        self.assertEqual(row["amount"], self.data["amount"])
