from datetime import timedelta
from unittest.mock import patch
from uuid import uuid4

from django.core.management import call_command
from django.test import TransactionTestCase

from .common import now, audit
from .models import Account, Session, Event
from .plan_models import Enrollment, Plan, PlanRevision, PlanPayment
from .refund_models import PlanRefund
from .renewal import process_due, process_owner
from .renewal_models import RenewalPolicy
from .tests import api, login

PATH = "me/renewal"


class RenewalTests(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.parent = login(0, "parent")
        self.other = login(4, "parent")
        self.admin = login(7, "admin")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.owner = Account.objects.get(phone="+2250700000000")
        self.create = self.enterContext(patch("core.jeko.create"))

    def seed(self, paid=False):
        self.plan = Plan.objects.create(published=True)
        self.terms = dict(days=30, price=5000 if paid else 0, name="Suivi")
        revision = PlanRevision.objects.create(plan=self.plan, terms=self.terms)
        self.entry = Enrollment.objects.create(
            owner=self.owner,
            revision=revision,
            mode="paid" if paid else "free",
            quote=3750 if paid else 0,
            expires=now() + timedelta(days=3),
        )
        if paid:
            self.payment = PlanPayment.objects.create(
                enrollment=self.entry,
                state="paid",
                method="wave",
                request_id=uuid4(),
                amount=3750,
                paid_at=now(),
                next_check=now(),
            )
            audit(None, "Abonnement confirmé par Jèko", self.entry, self.owner)
        self.enable = dict(
            enabled=True,
            version=0,
            days=30,
            amount=self.terms["price"],
            enrollment=str(self.entry.pk),
        )

    def expire(self):
        Enrollment.objects.filter(pk=self.entry.pk).update(
            expires=now() - timedelta(hours=1)
        )

    def test_consent_and_revocation(self):
        self.assertFalse(api(self.parent, PATH)["eligible"])
        self.seed()
        api(self.admin, PATH, status=403)
        api(self.other, PATH, self.enable, 409)
        api(self.parent, PATH, dict(self.enable, enabled=1), 422)
        api(self.parent, PATH, dict(self.enable, days=31), 409)
        self.assertTrue(api(self.parent, PATH, self.enable)["enabled"])
        api(self.parent, PATH, self.enable, 409)
        api(self.parent, PATH, dict(enabled=False, version=1))
        self.expire()
        process_due()
        self.assertEqual(Enrollment.objects.count(), 1)
        self.create.assert_not_called()

    def test_free_once_per_expiry(self):
        self.seed()
        api(self.parent, PATH, self.enable)
        process_owner(self.owner.pk)
        self.assertEqual(Enrollment.objects.count(), 1)
        self.expire()
        process_due()
        process_owner(self.owner.pk)
        process_due()
        self.assertEqual(Enrollment.objects.count(), 2)
        policy = RenewalPolicy.objects.get()
        self.assertEqual(policy.enrollment.mode, "free")
        self.assertTrue(policy.enrollment.expires > now())
        self.assertEqual(
            Event.objects.filter(
                recipient=self.owner, action="Formule gratuite renouvelée"
            ).count(),
            1,
        )

    def test_paid_only_quotes_catalogue_after_consent(self):
        self.seed(True)
        api(self.parent, PATH, dict(self.enable, amount=3750), 409)
        api(self.parent, PATH, self.enable)
        self.expire()
        process_due()
        process_due()
        item = RenewalPolicy.objects.get().enrollment
        self.assertEqual((item.mode, item.quote), ("quote", 5000))
        self.assertEqual(PlanPayment.objects.count(), 1)
        self.assertEqual(Enrollment.objects.count(), 2)
        self.assertTrue(
            Event.objects.filter(
                recipient=self.owner,
                resource=item.pk,
                action__startswith="Devis de renouvellement",
            ).exists()
        )
        Enrollment.objects.filter(pk=item.pk).update(expires=now() - timedelta(hours=1))
        process_due()
        self.assertFalse(RenewalPolicy.objects.get().enabled)
        self.assertEqual(Enrollment.objects.count(), 2)
        self.create.assert_not_called()

    def test_terms_changed(self):
        self.seed(True)
        api(self.parent, PATH, self.enable)
        Plan.objects.update(version=2)
        self.expire()
        process_due()
        self.assertFalse(RenewalPolicy.objects.get().enabled)
        self.assertEqual(Enrollment.objects.count(), 1)

    def test_pending_refund_stops_renewal(self):
        self.seed(True)
        api(self.parent, PATH, self.enable)
        PlanRefund.objects.create(payment=self.payment, amount=3750, reason="Test")
        self.expire()
        process_due()
        self.assertFalse(RenewalPolicy.objects.get().enabled)
        self.assertEqual(Enrollment.objects.count(), 1)

    def test_workers_share_one_expiry(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        from django.db import connections

        self.seed(True)
        api(self.parent, PATH, self.enable)
        self.expire()
        wait = Barrier(2)

        def worker():
            try:
                wait.wait(timeout=15)
                process_owner(self.owner.pk)
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            tasks = [pool.submit(worker) for _ in range(2)]
            for task in tasks:
                task.result()
        self.assertEqual(Enrollment.objects.filter(mode="quote").count(), 1)
        self.assertEqual(PlanPayment.objects.count(), 1)
        self.create.assert_not_called()

    def test_failed_batch_rolls_back_and_does_not_starve_following_families(self):
        self.seed()
        api(self.parent, PATH, self.enable)
        self.expire()
        for index in range(2):
            owner = Account.objects.create(
                roles=["parent"], phone=f"+225010000009{index}"
            )
            entry = Enrollment.objects.create(
                owner=owner,
                revision=self.entry.revision,
                mode="free",
                quote=0,
                expires=now() - timedelta(hours=1),
            )
            RenewalPolicy.objects.create(owner=owner, enrollment=entry, enabled=True)
        first = RenewalPolicy.objects.order_by("pk").first()

        def fail_first(actor, label, entry, recipient):
            if recipient.pk == first.owner_id:
                raise RuntimeError(str(recipient.pk))
            audit(actor, label, entry, recipient)

        with patch("core.renewal.BATCH_SIZE", 1), patch(
            "core.renewal.audit", side_effect=fail_first
        ):
            summary = process_due()
        self.assertEqual(
            summary,
            dict(processed=3, renewed=2, quoted=0, suspended=0, skipped=0, failed=1),
        )
        self.assertEqual(Enrollment.objects.filter(owner_id=first.owner_id).count(), 1)
        self.assertEqual(Enrollment.objects.count(), 5)
        self.assertEqual(process_due()["renewed"], 1)
        self.assertEqual(process_due()["processed"], 0)
        self.create.assert_not_called()
