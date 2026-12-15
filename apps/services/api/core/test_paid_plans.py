import json
import os
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from unittest.mock import patch
from uuid import uuid4

from django.core.management import call_command
from django.db import connections
from django.test import TransactionTestCase

from .common import now
from .models import Account, Enrollment, Event, Session
from .plan_models import PlanPayment
from .tests import api, login


class PaidPlans(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.parent = login(0, "parent")
        self.other = login(4, "parent")
        self.admin = login(7, "admin")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.store = str(uuid4())
        self.enterContext(
            patch.dict(
                os.environ,
                JEKO_ENABLED="1",
                JEKO_PAYMENT_METHODS="wave",
                JEKO_API_KEY="fake",
                JEKO_API_KEY_ID="fake",
                JEKO_STORE_ID=self.store,
                JEKO_SUCCESS_URL="https://example.org/success",
                JEKO_ERROR_URL="https://example.org/error",
            )
        )
        self.conn = self.enterContext(patch("core.jeko.HTTPSConnection")).return_value
        self.request_id = str(uuid4())
        self.url = "https://pay.jeko.africa/pay_request/pr/" + self.request_id
        self.conn.getresponse.side_effect = self.fake_response
        self.overrides = {}
        terms = dict(
            name="Soutien",
            tier="Premium",
            days=30,
            trial=7,
            price=5000,
            hours=10,
            children=2,
            discount=25,
            coupon="REDUC",
            sponsor="",
            published=True,
        )
        plan = api(self.admin, "admin/plans", terms)
        self.order = dict(plan=plan["id"], mode="quote", coupon="REDUC", version=1)
        enrollment = api(self.parent, "me/plans", self.order)
        self.path = "me/plans/" + enrollment["id"] + "/payment"
        self.cancel = self.path.replace("/payment", "/cancel")
        self.start = dict(action="start", amount=3750, method="wave", version=1)
        self.check = dict(action="check", version=1)

    def fake_response(self):
        method, path, *args = self.conn.request.call_args.args
        row = PlanPayment.objects.get()
        data = dict(
            id=self.request_id,
            storeId=self.store,
            type="redirect",
            paymentMethod="wave",
            reference="plan-" + row.pk.hex,
        )
        if method == "POST":
            self.assertEqual(json.loads(args[0])["amountCents"], 375000)
            data.update(status="pending", redirectUrl=self.url)
        else:
            self.assertEqual(path, "/partner_api/payment_requests/" + self.request_id)
            data.update(
                status="success",
                transaction=dict(
                    status="success", amount=dict(currency="XOF", amount=375000)
                ),
            )
        response = self.conn.getresponse.return_value
        response.status = 200
        response.getheader.return_value = "30"
        response.read.return_value = json.dumps(data | self.overrides).encode()
        return response

    def check_now(self):
        PlanPayment.objects.update(next_check=now() - timedelta(seconds=1))
        return api(self.parent, self.path, self.check)

    def test_quote_and_permissions(self):
        api(self.other, self.path, self.start, 404)
        api(self.admin, self.path, self.start, 403)
        api(self.parent, self.path, self.start | {"amount": 5000}, 409)
        api(self.parent, self.path, self.start | {"status": "paid"}, 422)
        api(self.parent, self.path, self.start | {"version": 2}, 409)
        Session.objects.update(sms_verified=False)
        api(self.parent, self.path, self.start, 403)
        self.conn.request.assert_not_called()

    def test_same_payment_policy_for_both_catalogs_and_subscription_start(self):
        for value, expected in (
            ("mtn, orange", ["mtn", "orange"]),
            ("", []),
            ("wave,", []),
        ):
            with self.subTest(value=value), patch.dict(
                os.environ, JEKO_PAYMENT_METHODS=value
            ):
                self.assertEqual(api(self.parent, "me")["jeko_methods"], expected)
                self.assertEqual(api(self.parent, "me/plans")["methods"], expected)
                api(self.parent, self.path, self.start, 422)
                self.assertFalse(PlanPayment.objects.exists())
        self.conn.request.assert_not_called()
        self.assertEqual(api(self.parent, self.path, self.start)["status"], "pending")
        with patch.dict(os.environ, JEKO_PAYMENT_METHODS=""):
            self.assertEqual(self.check_now()["status"], "paid")
            listing = api(self.parent, "me/plans")
            self.assertEqual(listing["methods"], [])
            self.assertEqual(listing["history"][0]["payment"], "paid")
        self.assertEqual(
            [call.args[0] for call in self.conn.request.call_args_list], ["POST", "GET"]
        )

    def test_merchant_verification(self):
        result = api(self.parent, self.path, self.start)
        self.assertEqual(result["redirect"], self.url)
        self.assertEqual(api(self.parent, self.path, self.start), result)
        self.conn.request.assert_called_once()
        api(self.parent, self.cancel, dict(version=1), 409)
        for bad in (
            {"reference": "other"},
            {"id": str(uuid4())},
            {"storeId": str(uuid4())},
            {
                "transaction": dict(
                    status="success", amount=dict(currency="EUR", amount=375000)
                )
            },
            {
                "transaction": dict(
                    status="success", amount=dict(currency="XOF", amount=375001)
                )
            },
        ):
            self.overrides = bad
            self.assertEqual(self.check_now()["status"], "pending")
            self.assertEqual(Enrollment.objects.get().mode, "quote")
        Enrollment.objects.update(expires=now() - timedelta(days=1))
        api(self.parent, "me/plans", self.order, 409)
        self.overrides = {}
        self.assertEqual(self.check_now()["status"], "paid")
        row = Enrollment.objects.get()
        self.assertEqual(row.expires, row.payment.paid_at + timedelta(days=30))
        self.assertEqual(api(self.parent, self.path, self.check)["status"], "paid")
        self.assertEqual(
            api(self.parent, "me/plans")["history"][0]["state"], "Payant actif"
        )
        self.assertEqual(
            Event.objects.filter(action="Abonnement confirmé par Jèko").count(), 1
        )
        api(self.parent, self.cancel, dict(version=2), 409)

    def test_creation_uncertainty(self):
        self.conn.getresponse.side_effect = TimeoutError()
        for _ in range(2):
            self.assertEqual(
                api(self.parent, self.path, self.start)["status"], "review"
            )
        self.conn.request.assert_called_once()
        api(self.parent, self.cancel, dict(version=1), 409)

    def test_concurrent_start(self):
        from django.test import Client

        def send(_):
            client = Client()
            client.cookies.update(self.parent.cookies)
            try:
                return api(client, self.path, self.start)
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(send, range(2)))
        self.assertEqual(PlanPayment.objects.count(), 1)
        self.conn.request.assert_called_once()
        self.assertIn("pending", [row["status"] for row in results])

    def test_background_verification_only(self):
        from .paid_plans import reconcile

        api(self.parent, self.path, self.start)
        PlanPayment.objects.update(next_check=now() - timedelta(seconds=1))
        reconcile()
        reconcile()
        self.assertEqual(
            [call.args[0] for call in self.conn.request.call_args_list], ["POST", "GET"]
        )
        self.assertEqual(PlanPayment.objects.get().state, "paid")

    def test_recover_missing_id_by_read_only_lookup(self):
        self.conn.getresponse.side_effect = TimeoutError()
        api(self.parent, self.path, self.start)
        root = "admin/subscriptions"
        api(self.other, root, status=403)
        data = api(self.admin, root)
        self.assertEqual(data["stats"]["review"], 1)
        record = data["items"][0]
        path = f"{root}/{record['id']}/verify"
        body = dict(requestId=self.request_id)
        api(self.parent, path, body, 403)
        api(self.admin, path, body, 409)
        PlanPayment.objects.update(created=now() - timedelta(minutes=3))
        self.conn.getresponse.side_effect = self.fake_response
        self.overrides = {"reference": "other"}
        self.assertFalse(api(self.admin, path, body)["verified"])
        self.assertIsNone(PlanPayment.objects.get().request_id)
        self.assertEqual(api(self.parent, "me/billing")["items"], [])
        PlanPayment.objects.update(next_check=now() - timedelta(seconds=1))
        self.overrides = {}
        self.assertEqual(
            api(self.admin, path, body), dict(status="paid", verified=True)
        )
        stats = api(self.admin, root)["stats"]
        self.assertEqual(
            (stats["active"], stats["revenue"], stats["review"]), (1, 3750, 0)
        )
        receipt = api(self.parent, "me/billing")["items"][0]
        self.assertEqual((receipt["amount"], receipt["source"]), (3750, "subscription"))
        self.assertEqual(
            [call.args[0] for call in self.conn.request.call_args_list],
            ["POST", "GET", "GET"],
        )
