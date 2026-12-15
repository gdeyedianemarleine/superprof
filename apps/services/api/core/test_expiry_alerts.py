from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

from django.db import connections
from django.test import TransactionTestCase

from .common import audit, now
from .expiry_alerts import EARLY, LAST, process_alerts
from .models import Account, Enrollment, Event, PlanPayment
from .plan_models import Plan, PlanRevision
from .refund_models import PlanRefund


class ExpiryAlerts(TransactionTestCase):
    def setUp(self):
        self.stamp = now()
        self.owner = Account.objects.create(phone="+2250100000000", roles=["parent"])
        self.entry = Enrollment.objects.create(
            owner=self.owner,
            revision=PlanRevision.objects.create(
                plan=Plan.objects.create(published=True), terms={"price": 0}
            ),
            mode="free",
            quote=0,
            expires=self.stamp + timedelta(hours=72),
        )
        self.alerts = Event.objects.filter(action__startswith="Abonnement •")
        self.push = self.enterContext(patch("core.common.notify_inbox"))

    def run_at(self, hours):
        with patch(
            "core.expiry_alerts.now", return_value=self.stamp + timedelta(hours=hours)
        ):
            return process_alerts()

    def test_boundaries_and_private_inbox(self):
        self.assertEqual(self.run_at(-1)["sent"], 0)
        self.assertEqual(self.run_at(0)["sent"], 1)
        self.assertEqual(self.run_at(47)["processed"], 0)
        self.assertEqual(self.run_at(48)["sent"], 1)
        self.assertEqual(self.run_at(71)["processed"], 0)
        self.assertEqual(self.run_at(72)["processed"], 0)
        for event, prefix in zip(
            self.alerts.order_by("created"), [EARLY, LAST], strict=True
        ):
            self.assertTrue(event.action.startswith(prefix))
            self.assertIn(self.entry.expires.strftime("%d/%m/%Y"), event.action)
            self.assertEqual(event.recipient_id, self.owner.pk)
            self.assertEqual(event.resource, self.entry.pk)
            self.assertNotIn(self.owner.phone, event.action)
        self.assertEqual(self.push.call_count, 2)
        self.push.assert_called_with(self.owner.pk)

    def test_cancelled_inactive_and_quote_excluded(self):
        for fields in [dict(active=False), dict(fixture=True), dict(roles=["teacher"])]:
            Account.objects.update(**fields)
            self.assertEqual(self.run_at(1)["processed"], 0)
            Account.objects.update(active=True, fixture=False, roles=["parent"])
        Enrollment.objects.update(mode="quote")
        self.assertEqual(self.run_at(1)["processed"], 0)
        Enrollment.objects.update(mode="free", cancelled=self.stamp)
        self.assertEqual(self.run_at(1)["processed"], 0)
        self.push.assert_not_called()

    def test_paid_requires_proof_and_no_refund(self):
        Enrollment.objects.update(mode="paid", quote=5000)
        payment = PlanPayment.objects.create(
            enrollment=self.entry,
            amount=5000,
            method="wave",
            state="paid",
            request_id=uuid4(),
            paid_at=self.stamp,
            next_check=self.stamp,
        )
        self.assertEqual(self.run_at(1)["sent"], 0)
        audit(None, "Abonnement confirmé par Jèko", self.entry, self.owner)
        refund = PlanRefund.objects.create(payment=payment, amount=5000, reason="Privé")
        self.assertEqual(self.run_at(2)["sent"], 0)
        refund.state = "declined"
        refund.save()
        self.assertEqual(self.run_at(3)["sent"], 1)

    def test_trial_only_current_window_after_failure(self):
        PlanRevision.objects.update(terms={"price": 5000, "trial": 3})
        Enrollment.objects.update(mode="trial")
        with patch("core.expiry_alerts.audit", side_effect=RuntimeError):
            self.assertEqual(self.run_at(47)["failed"], 1)
        self.assertEqual(self.run_at(49)["sent"], 1)
        event = self.alerts.get()
        self.assertTrue(event.action.startswith(LAST))
        self.assertIn("essai", event.action)

    def test_concurrent_workers(self):
        barrier = Barrier(2)

        def worker():
            try:
                barrier.wait(timeout=15)
                return process_alerts()
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            tasks = [pool.submit(worker) for _ in range(2)]
            results = [task.result() for task in tasks]
        self.assertEqual(sum(r["sent"] for r in results), 1)
        self.assertEqual(sum(r["failed"] for r in results), 0)
        self.assertEqual(self.alerts.count(), 1)

    def test_beat_dispatch_and_partial_failure(self):
        from .tasks import app, notify_subscriptions

        job = app.conf.beat_schedule["subscription-alerts"]
        self.assertEqual(job["task"], notify_subscriptions.name)
        self.assertEqual(job["schedule"], 900)
        self.assertEqual(notify_subscriptions()["sent"], 1)
        self.assertEqual(notify_subscriptions()["sent"], 0)
        with patch("core.expiry_alerts.process_alerts", return_value={"failed": 1}):
            with self.assertRaises(RuntimeError):
                notify_subscriptions()
