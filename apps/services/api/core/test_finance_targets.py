"""Budgets et rapprochement, sans transfert d’argent."""

from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime
from threading import Barrier
from unittest.mock import patch

from django.db import connections
from django.test import TransactionTestCase

from . import tests, test_settlements
from .budget_target_models import BudgetTarget
from .finance_targets import ROOT
from .models import Event, Session, Settlement

api = tests.api


class FinanceTargetTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    post = test_settlements.SettlementFlows.post

    def setUp(self):
        test_settlements.SettlementFlows.setUp(self)
        test_settlements.SettlementFlows.enable_admin(self)
        self.stamp = datetime(2031, 6, 8, 12, tzinfo=UTC)
        self.enterContext(patch("core.finance_targets.now", return_value=self.stamp))
        self.data = dict(month="2031-06", amount=600, version=0)

    def test_admin_web_verified(self):
        for actor in [self.p, self.teacher]:
            api(actor, ROOT, status=403)
            api(actor, ROOT, self.data, 403)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        api(self.admin, ROOT, status=403)
        self.admin.defaults.pop("HTTP_X_MOBILE")
        Session.objects.filter(role="admin").update(sms_verified=False)
        api(self.admin, ROOT, status=403)
        self.assertFalse(BudgetTarget.objects.exists())

    def test_validated_period_and_amount(self):
        api(self.admin, ROOT + "?year=2031&year=2031", status=422)
        api(self.admin, ROOT + "?year=2100", status=422)
        for value in [0, -1, 1.0, True, 10**12]:
            api(self.admin, ROOT, self.data | dict(amount=value), 422)
        api(self.admin, ROOT, self.data | dict(month="2031-13"), 422)
        api(self.admin, ROOT, self.data | dict(month="2031-05"), 409)
        api(self.admin, ROOT, self.data | dict(earned=1000), 422)
        self.assertFalse(BudgetTarget.objects.exists())

    def test_verified_only_and_no_double_count(self):
        self.post()
        Settlement.objects.update(created=self.stamp)
        result = api(self.admin, ROOT, self.data)
        self.assertEqual(
            (len(result["items"]), result["planned"], result["earned"]), (12, 600, 500)
        )
        self.assertFalse(result["items"][4]["editable"])
        june = result["items"][5]
        self.assertEqual((june["count"], june["delta"], june["version"]), (1, -100, 1))
        self.assertTrue(june["editable"])
        self.assertEqual(api(self.admin, ROOT + "?year=2030")["earned"], 0)
        api(self.admin, ROOT, self.data, 409)
        revised = api(self.admin, ROOT, self.data | dict(version=1, amount=450))
        self.assertEqual(revised["items"][5]["delta"], 50)
        Event.objects.filter(action="Confirmé par Jèko").delete()
        self.assertEqual(api(self.admin, ROOT)["earned"], 0)
        off = api(self.admin, ROOT, self.data | dict(version=2, amount=0))
        self.assertIsNone(off["items"][5]["delta"])
        self.assertEqual(
            Event.objects.filter(
                action__startswith="Budget commissions", actor__isnull=False
            ).count(),
            3,
        )

    def test_concurrent_creations_and_edits(self):
        for version in [0, 1]:
            gate = Barrier(2, timeout=15)

            def write(value):
                try:
                    gate.wait()
                    return self.admin.post(
                        "/api/v1/" + ROOT,
                        self.data | dict(version=version, amount=value + version * 10),
                        content_type="application/json",
                        HTTP_X_MINPROF="1",
                    ).status_code
                finally:
                    connections.close_all()

            with ThreadPoolExecutor(max_workers=2) as pool:
                self.assertEqual(sorted(pool.map(write, [100, 200])), [200, 409])
            self.assertEqual(BudgetTarget.objects.get().version, version + 1)
