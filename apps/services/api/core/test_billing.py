from base64 import b64decode
from unittest.mock import patch
from uuid import uuid4

from django.test import TransactionTestCase

from . import tests
from .billing import ADMIN, MINE
from .common import audit, now
from .models import Account, Booking, Checkout, Event, Refund, Session, Settlement
from .plan_models import Enrollment, Plan, PlanPayment, PlanRevision


class BillingTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.admin = tests.login(7, "admin")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.enterContext(
            patch(
                "core.jeko._request", side_effect=AssertionError("Aucun appel marchand")
            )
        )
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.b = Booking.objects.get()
        self.owner = self.b.quote.parent
        self.b.payment = "Confirmé par Jèko"
        self.b.state = "Terminée"
        self.b.save()
        self.c = Checkout.objects.create(
            booking=self.b,
            state="success",
            amount=5000,
            method="wave",
            request_id=uuid4(),
            next_check=now(),
        )

    def test_proof_and_scope(self):
        tests.api(self.p, ADMIN, status=403)
        tests.api(self.admin, MINE, status=403)
        for query in (
            "month=2026-14",
            "export=pdf",
            "page=0",
            "kind=receipt&kind=credit",
            "owner=all",
        ):
            tests.api(self.p, MINE + "?" + query, status=422)
        self.assertEqual(tests.api(self.p, MINE)["items"], [])
        audit(None, self.b.payment, self.b, self.owner)
        item = tests.api(self.p, MINE)["items"][0]
        self.assertEqual(tests.api(self.admin, ADMIN)["items"], [item])
        self.assertEqual(tests.api(self.other, MINE)["items"], [])
        tests.api(self.teacher, MINE, status=403)
        path = MINE + "?export=pdf&number=" + item["number"]
        tests.api(self.other, path, status=404)
        self.assertTrue(b64decode(tests.api(self.p, path)["data"]).startswith(b"%PDF"))
        self.assertNotIn(str(self.c.request_id), str(item))
        self.assertNotIn(self.owner.phone, str(item))
        Checkout.objects.update(amount=5001)
        tests.api(self.p, path, status=404)
        Session.objects.update(sms_verified=False)
        tests.api(self.p, MINE, status=403)

    def test_credits_and_period(self):
        audit(None, self.b.payment, self.b, self.owner)
        ref = tests.api(self.p, MINE)["items"][0]["number"]
        refund = Refund.objects.create(checkout=self.c, amount=1000, reason="Privé")
        Settlement.objects.create(
            checkout=self.c,
            refund=refund,
            amount=1000,
            external_hash="private",
            evidence_hash="proof",
        )
        self.assertEqual(tests.api(self.p, MINE + "?kind=credit")["items"], [])
        Refund.objects.update(state="confirmed")
        result = tests.api(self.p, MINE + "?export=csv")
        self.assertEqual(
            result["totals"], dict(receipts=5000, credits=1000, net=4000, count=2)
        )
        self.assertIn(ref, result["csv"])
        self.assertNotIn("private", result["csv"])
        self.assertTrue(
            Event.objects.filter(action="Export CSV des justificatifs").exists()
        )
        Event.objects.filter(resource=self.b.pk, action=self.b.payment).update(
            created=now().replace(year=2004)
        )
        result = tests.api(self.p, MINE)
        self.assertEqual(result["totals"]["net"], -1000)
        self.assertEqual(result["items"][0]["original"], ref)

    def test_subscription_only_after_verification(self):
        revision = PlanRevision.objects.create(
            plan=Plan.objects.create(), terms={"price": 5000, "days": 30}
        )
        entry = Enrollment.objects.create(
            owner=self.owner, revision=revision, mode="paid", quote=5000, expires=now()
        )
        payment = PlanPayment.objects.create(
            enrollment=entry,
            amount=5000,
            method="wave",
            request_id=uuid4(),
            next_check=now(),
        )
        self.assertEqual(tests.api(self.p, MINE)["items"], [])
        PlanPayment.objects.filter(pk=payment.pk).update(state="paid", paid_at=now())
        self.assertEqual(tests.api(self.p, MINE)["items"], [])
        audit(None, "Abonnement confirmé par Jèko", entry, self.owner)
        self.assertEqual(tests.api(self.p, MINE)["items"][0]["source"], "subscription")
        self.assertEqual(tests.api(self.other, MINE)["items"], [])
        Enrollment.objects.update(quote=2500)
        self.assertEqual(tests.api(self.p, MINE)["items"], [])
