import os
from unittest.mock import patch
from uuid import uuid4
from django.test import TransactionTestCase, override_settings
from . import tests, checkout, jeko
from .models import Booking, Account, Checkout, Session, Ticket
from .common import now


class Payments(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        self.enterContext(patch.dict(os.environ, JEKO_PAYMENT_METHODS="wave"))
        tests.Pilot.setUp(self)
        self.base = self.reserve()
        self.b = Booking.objects.get()
        self.path = f"payments/{self.b.pk}/jeko"
        self.data = dict(version=1, method="wave", confirm=True)
        Booking.objects.update(state="Terminée")
        for path in (
            "core.checkout.jeko.configured",
            "core.checkout.sms.gateway_configured",
        ):
            p = patch(path, return_value=True)
            p.start()
            self.addCleanup(p.stop)
        self.provider = patch(
            "core.jeko._request", side_effect=AssertionError("Aucun appel marchand")
        )
        self.provider.start()
        self.addCleanup(self.provider.stop)

    def enable(self):
        Account.objects.filter(pk__in=[self.b.tutor_id, self.b.quote.parent_id]).update(
            fixture=False
        )
        Session.objects.filter(owner=self.b.quote.parent).update(sms_verified=True)

    def test_scope_and_price(self):
        tests.api(self.p, self.path, self.data, 403)
        self.enable()
        tests.api(self.teacher, self.path, self.data, 403)
        tests.api(self.other, self.path, status=403)
        tests.api(self.p, self.path, self.data | dict(amount=1), 422)
        tests.api(self.p, self.path, self.data | dict(confirm=False), 422)
        tests.api(self.p, self.path, self.data | dict(version=2), 409)
        with patch("core.checkout.jeko.configured", return_value=False):
            tests.api(self.p, self.path, self.data, 503)
        self.assertFalse(Checkout.objects.exists())

    def start(self):
        self.enable()
        result = tests.api(self.p, self.path, self.data)
        self.assertEqual(result, tests.api(self.p, self.path, self.data))
        self.assertEqual(result["amount"], 5000)
        tests.api(self.p, self.base + "/actions", dict(version=2, action="paid"), 409)

    def test_uncertain_creation_not_retried(self):
        self.start()
        with patch("core.jeko.create", side_effect=jeko.JekoError) as create:
            checkout.reconcile()
            Checkout.objects.update(next_check=now())
            checkout.reconcile()
            create.assert_called_once()
        self.assertEqual(Checkout.objects.get().state, "uncertain")

    def test_method_policy_blocks_new_and_queued_checkouts(self):
        self.enable()
        for value, expected in (
            ("orange, mtn", ["orange", "mtn"]),
            ("", []),
            ("wave,?", []),
        ):
            with self.subTest(value=value), patch.dict(
                os.environ, JEKO_PAYMENT_METHODS=value
            ):
                self.assertEqual(tests.api(self.p, "me")["jeko_methods"], expected)
                tests.api(self.p, self.path, self.data, 422)
                self.assertFalse(Checkout.objects.exists())
        tests.api(self.p, self.path, self.data)
        with patch.dict(os.environ, JEKO_PAYMENT_METHODS="orange"), patch(
            "core.jeko.create"
        ) as create:
            checkout.reconcile()
            create.assert_not_called()
        self.assertEqual(Checkout.objects.get().state, "cancelled")

    def test_suspended_collection_preserves_reconciliation_and_receipt(self):
        result = self.pending()
        with patch.dict(os.environ, JEKO_PAYMENT_METHODS=""), patch(
            "core.jeko.retrieve", return_value=result
        ):
            checkout.reconcile()
            self.assertEqual(tests.api(self.p, self.path)["state"], "success")
            receipt = tests.api(self.p, f"payments/{self.b.pk}/receipt")
            self.assertEqual(receipt["method"], "wave")

    def pending(self):
        self.start()
        identifier = str(uuid4())
        response = dict(
            id=identifier,
            status="pending",
            redirectUrl="https://pay.jeko.africa/pay_request/pr/" + identifier,
        )
        with patch("core.jeko.create", return_value=response) as create:
            checkout.reconcile()
            create.assert_called_once_with(str(Checkout.objects.get().pk), 5000, "wave")
        self.assertEqual(
            tests.api(self.p, self.path)["redirect"], response["redirectUrl"]
        )
        self.assertEqual(Booking.objects.get().payment, "")
        Checkout.objects.update(next_check=now())
        return response | dict(status="success")

    def test_reconciliation_once(self):
        with patch("core.jeko.retrieve", return_value=self.pending()) as retrieve:
            checkout.reconcile()
            checkout.reconcile()
            retrieve.assert_called_once()
        self.assertEqual(Booking.objects.get().payment, "Confirmé par Jèko")
        self.assertEqual(tests.api(self.p, self.path)["redirect"], "")

    def test_receipt_needs_reconciliation_and_belongs_to_parent(self):
        path = f"payments/{self.b.pk}/receipt"
        tests.api(self.p, path, status=403)
        response = self.pending()
        tests.api(self.p, path, status=409)
        with patch("core.jeko.retrieve", return_value=response):
            checkout.reconcile()
        result = tests.api(self.p, path)
        self.assertEqual(result, tests.api(self.p, path))
        self.assertEqual(
            set(result),
            {"reference", "confirmed_at", "lesson_at", "method", "amount", "currency"},
        )
        self.assertEqual(
            result["reference"], "MP-" + Checkout.objects.get().pk.hex.upper()
        )
        self.assertEqual((result["amount"], result["currency"]), (5000, "XOF"))
        tests.api(self.teacher, path, status=403)
        tests.api(self.other, path, status=403)
        Checkout.objects.update(amount=5001)
        tests.api(self.p, path, status=409)
        Checkout.objects.update(amount=5000)
        Ticket.objects.create(author=self.b.tutor, booking=self.b, reason="Litige")
        tests.api(self.p, path, status=409)

    def test_disputed_payment_is_held(self):
        result = self.pending()
        Ticket.objects.create(author=self.b.tutor, booking=self.b, reason="Litige")
        self.assertEqual(tests.api(self.p, self.path)["redirect"], "")
        with patch("core.jeko.retrieve", return_value=result):
            checkout.reconcile()
        self.assertEqual(Checkout.objects.get().state, "review")
        self.assertEqual(Booking.objects.get().payment, "")

    @override_settings(EXTERNAL=True)
    def test_demo_disabled(self):
        tests.api(self.p, "auth/demo", dict(account=0, role="parent"), 403)
        tests.api(self.p, "me", status=401)
