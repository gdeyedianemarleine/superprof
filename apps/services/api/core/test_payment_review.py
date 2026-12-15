from unittest.mock import patch
from uuid import uuid4
from django.test import TransactionTestCase
from . import tests
from .common import audit, now
from .models import Account, Booking, Checkout, Session, Settlement, Event


class PaymentReviewTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    route = "admin/payment-review"

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.admin = tests.login(7, "admin")
        self.family = tests.login(0, "parent")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        b = Booking.objects.get()
        self.b = b
        self.c = Checkout.objects.create(
            booking=b,
            amount=5000,
            method="wave",
            state="pending",
            next_check=now(),
            request_id=uuid4(),
            redirect="secret",
        )

    def test_restricted(self):
        tests.api(self.family, self.route, status=403)
        for q in ("days=1", "page=0", "status=unknown", "page=1&page=2"):
            tests.api(self.admin, self.route + "?" + q, status=422)
        Session.objects.update(sms_verified=False)
        tests.api(self.admin, self.route, status=403)

    def test_verified_only(self):
        def read(query=""):
            return tests.api(self.admin, self.route + query)

        self.assertEqual(read()["totals"]["pending"], 1)
        Checkout.objects.update(state="error")
        self.assertEqual(read()["totals"]["failed"], 1)
        Checkout.objects.update(state="success")
        Booking.objects.update(payment="Confirmé par Jèko", state="Terminée")
        self.assertEqual(read()["totals"]["review"], 1)
        audit(None, "Confirmé par Jèko", self.b, self.b.quote.parent)
        Settlement.objects.create(
            checkout=self.c,
            amount=4300,
            commission=700,
            external_hash="external",
            evidence_hash="evidence",
        )
        data = read()
        self.assertEqual(data["totals"]["gross"], 5000)
        self.assertEqual(data["totals"]["commission"], 700)
        self.assertEqual(data["totals"]["transferred"], 4300)
        self.assertNotIn("secret", str(data))
        self.assertNotIn(str(self.c.request_id), str(data))
        self.assertEqual(read("?status=failed")["items"], [])
        self.assertTrue(
            Event.objects.filter(action="Consultation du rapprochement Jèko").exists()
        )
        Account.objects.filter(pk=self.b.tutor_id).update(fixture=True)
        self.assertEqual(read()["items"], [])
