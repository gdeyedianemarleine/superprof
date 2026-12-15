"""A147 A162–165 A167 A168. Résultat mensuel et écritures privées."""

from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime
from threading import Barrier
from unittest.mock import patch
from django.db import connections
from django.test import TransactionTestCase

from . import tests, test_settlements
from .budget_target_models import BudgetTarget
from .cost_ledger import ROOT
from .cost_models import CostEntry, CostProjection
from .models import Event, Session, Settlement

api = tests.api


class CostLedgerTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    post = test_settlements.SettlementFlows.post

    def setUp(self):
        test_settlements.SettlementFlows.setUp(self)
        test_settlements.SettlementFlows.enable_admin(self)
        self.stamp = datetime(2031, 6, 8, 12, tzinfo=UTC)
        self.enterContext(patch("core.cost_ledger.now", return_value=self.stamp))
        self.data = dict(
            month="2031-06",
            action="add",
            kind="expense",
            amount=100,
            day="2031-06-08",
            reference="CI-OPS-052",
        )
        self.plan = dict(month="2031-06", action="project", amount=300, version=0)

    def test_accounting_and_ledger(self):
        self.post()
        Settlement.objects.update(created=self.stamp)
        for kind in ["tax", "expense", "charge"]:
            report = api(
                self.admin, ROOT, self.data | dict(kind=kind, reference="CI-" + kind)
            )
        self.assertEqual(
            [report[k] for k in ("earned", "spent", "net")], [500, 300, 200]
        )
        self.assertEqual(report["totals"]["tax"], 100)
        self.assertTrue(
            all("CI-EXPENSE" not in row.encrypted for row in CostEntry.objects.all())
        )
        self.assertFalse(Event.objects.filter(action__contains="CI-EXPENSE").exists())
        self.assertEqual(api(self.admin, ROOT + "?month=2031-05")["totals"]["count"], 0)
        Event.objects.filter(action="Confirmé par Jèko").delete()
        self.assertEqual(api(self.admin, ROOT)["net"], -300)
        self.assertIsNone(api(self.admin, ROOT + "?month=2031-07")["net"])

    def test_void_preserves_history_and_export(self):
        report = api(self.admin, ROOT, self.data)
        identifier = report["items"][0]["id"]
        void = dict(
            action="void", month="2031-06", id=identifier, version=1, reason="mistake"
        )
        api(self.admin, ROOT, void | dict(month="2031-05"), 404)
        api(self.admin, ROOT, void)
        report = api(self.admin, ROOT, void)
        self.assertEqual(report["spent"], 0)
        self.assertEqual(report["totals"]["count"], 1)
        self.assertTrue(report["items"][0]["voided"])
        self.assertEqual(
            Event.objects.filter(action="Écriture de dépense annulée").count(), 1
        )
        api(self.admin, ROOT, void | dict(reason="duplicate"), 409)
        api(self.admin, ROOT, self.data, 409)
        csv = api(self.admin, ROOT + "?export=csv")["csv"]
        self.assertIn(";CI-OPS-052;Dépense;100;0;", csv)
        self.assertNotIn(
            "CI-OPS-052", api(self.admin, ROOT + "?export=csv&month=2031-05")["csv"]
        )

    def test_manual_forecast_only(self):
        result = api(self.admin, ROOT, self.plan)
        self.assertIsNone(result["projected"])
        BudgetTarget.objects.create(month=self.stamp.date().replace(day=1), amount=600)
        self.assertEqual(api(self.admin, ROOT)["projected"], 300)
        api(self.admin, ROOT, self.plan | dict(amount=900), 409)
        result = api(self.admin, ROOT, self.plan | dict(version=1, amount=900))
        self.assertEqual(result["projected"], -300)
        self.assertEqual(result["spent"], 0)
        self.assertEqual(CostProjection.objects.get().version, 2)
        api(self.admin, ROOT, self.plan | dict(month="2031-05"), 409)

    def test_concurrent_idempotency(self):
        gate = Barrier(2, timeout=15)

        def submit(i):
            try:
                gate.wait()
                return self.admin.post(
                    "/api/v1/" + ROOT,
                    self.data | dict(reference=["ci-F-1", "CI-F-1"][i]),
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(submit, range(2))), [200, 200])
        self.assertEqual(CostEntry.objects.count(), 1)
        self.assertEqual(Event.objects.filter(action="Dépense inscrite").count(), 1)
        api(self.admin, ROOT, self.data | dict(reference="CI-F-1", amount=250), 409)

    def test_access_and_validation(self):
        for client in [self.teacher, self.p]:
            api(client, ROOT + "?export=csv", status=403)
            api(client, ROOT, self.data, 403)
        for changes in [
            dict(reference="=CMD"),
            dict(amount=0),
            dict(amount=True),
            dict(day="2031-06-09"),
            dict(day="2031-05-31"),
            dict(kind="income"),
            dict(extra=True),
        ]:
            api(self.admin, ROOT, self.data | changes, 422)
        api(self.admin, ROOT + "?page=1&export=csv", status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        api(self.admin, ROOT, status=403)
        self.admin.defaults.clear()
        Session.objects.filter(role="admin").update(sms_verified=False)
        api(self.admin, ROOT, status=403)
        self.assertFalse(CostEntry.objects.exists())
