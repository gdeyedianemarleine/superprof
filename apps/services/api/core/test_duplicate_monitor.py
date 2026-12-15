"""Contrôle humain des paiements, sans débit, annulation ou remboursement."""

from datetime import timedelta
from uuid import uuid4

from django.test import TransactionTestCase

from . import tests, test_settlements
from .common import audit, now
from .duplicate_monitor import LABELS, ROOT
from .models import Event, Session, PlanPayment, Enrollment, Settlement
from .plan_models import Plan, PlanRevision


class DuplicateTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        test_settlements.SettlementFlows.setUp(self)
        test_settlements.SettlementFlows.enable_admin(self)
        self.revision = PlanRevision.objects.create(
            plan=Plan.objects.create(published=True),
            terms=dict(name="Suivi", price=5000),
        )
        self.stamp = now()

    def paid(self, minutes=0, request=None, evidence=True):
        entry = Enrollment.objects.create(
            owner=self.owner,
            revision=self.revision,
            mode="paid",
            quote=5000,
            expires=now() + timedelta(days=30),
        )
        order = PlanPayment.objects.create(
            enrollment=entry,
            amount=5000,
            state="paid",
            method="wave",
            request_id=request or uuid4(),
            paid_at=self.stamp - timedelta(minutes=minutes),
            next_check=self.stamp,
        )
        if evidence:
            audit(None, "Abonnement confirmé par Jèko", entry, self.owner)
        return order

    def test_access(self):
        tests.api(self.teacher, ROOT, status=403)
        tests.api(self.p, ROOT, status=403)
        for query in ("days=1", "status=paid", "page=1&page=1", "owner=abc"):
            tests.api(self.admin, ROOT + "?" + query, status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ROOT, status=403)
        self.admin.defaults.clear()
        Session.objects.filter(role="admin").update(sms_verified=False)
        tests.api(self.admin, ROOT, status=403)

    def test_reference_between_ledgers(self):
        order = self.paid(request=self.c.request_id)
        result = tests.api(self.admin, ROOT)
        self.assertEqual(result["totals"]["open"], 1)
        item = result["items"][0]
        self.assertEqual(item["reason"], "reference")
        self.assertEqual(
            {p["kind"] for p in item["payments"]}, {"subscription", "lesson"}
        )
        self.assertNotIn(self.owner.phone, str(result))
        self.assertNotIn(str(self.owner.pk), str(result))
        self.assertNotIn(str(order.request_id), str(result))
        self.assertNotIn(str(self.c.pk), str(result))
        Event.objects.filter(action="Confirmé par Jèko").delete()
        self.assertFalse(tests.api(self.admin, ROOT)["items"])

    def test_close_only_verified_and_in_range(self):
        self.paid(0)
        self.paid(3, evidence=False)
        self.paid(11)
        self.paid(12000)
        self.paid(12002)
        self.assertFalse(tests.api(self.admin, ROOT + "?days=7")["items"])
        self.assertEqual(tests.api(self.admin, ROOT)["totals"]["open"], 1)
        self.paid(21)
        case = tests.api(self.admin, ROOT + "?days=7")["items"][0]
        self.assertEqual(case["reason"], "close")
        self.assertEqual(case["payments"][0]["amount"], 5000)

    def test_review_idempotent_and_stale(self):
        self.paid()
        self.paid(1)
        row = tests.api(self.admin, ROOT)["items"][0]
        route = ROOT + "/" + row["id"]
        decision = dict(version=0, decision="escalated", days=30)
        tests.api(self.p, route, decision, 403)
        tests.api(self.admin, route, decision | {"decision": "refund"}, 422)
        result = tests.api(self.admin, route, decision)
        self.assertEqual(result, tests.api(self.admin, route, decision))
        self.assertEqual(Event.objects.filter(action=LABELS["escalated"]).count(), 1)
        tests.api(self.admin, route, decision | {"decision": "distinct"}, 409)
        self.assertFalse(tests.api(self.admin, ROOT + "?status=open")["items"])
        tests.api(self.admin, route, decision | {"decision": "distinct", "version": 1})
        self.assertEqual(tests.api(self.admin, ROOT)["totals"]["distinct"], 1)
        self.assertEqual(PlanPayment.objects.filter(state="paid").count(), 2)
        self.assertFalse(Settlement.objects.exists())
        Event.objects.filter(action="Abonnement confirmé par Jèko").delete()
        tests.api(self.admin, route, decision, 409)
