from base64 import b64encode
from datetime import timedelta
from hashlib import sha256
import json
import os
from unittest.mock import patch
from uuid import uuid4

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from django.test import TransactionTestCase
from . import tests
from .common import Failure, audit, now
from .models import Account, Booking, Checkout, Session, Settlement
from .plan_models import Plan, PlanRevision, Enrollment, PlanPayment
from .plan_refunds import ADMIN, record_confirmation
from .refund_models import PlanRefund
from .allowance_models import AllowanceUse


class PlanRefundTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.admin = tests.login(7, "admin")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.booking = Booking.objects.get()
        self.owner = self.booking.quote.parent
        self.rev = PlanRevision.objects.create(
            plan=Plan.objects.create(), terms={"hours": 0, "name": "Soutien"}
        )
        self.item = Enrollment.objects.create(
            owner=self.owner,
            revision=self.rev,
            mode="paid",
            quote=5000,
            expires=now() + timedelta(days=10),
        )
        self.payment = PlanPayment.objects.create(
            enrollment=self.item,
            amount=5000,
            method="wave",
            state="paid",
            request_id=uuid4(),
            paid_at=now(),
            next_check=now(),
        )
        audit(None, "Abonnement confirmé par Jèko", self.item, self.owner)
        self.path = f"me/plans/{self.item.pk}/refunds"
        self.req = dict(version=1, reason="Interruption du service", amount=1000)
        self.key = Ed25519PrivateKey.generate()
        self.enterContext(
            patch.dict(
                os.environ,
                MINPROF_REFUND_PUBLIC_KEY=b64encode(
                    self.key.public_key().public_bytes_raw()
                ).decode(),
            )
        )

    def request(self, amount=1000):
        result = tests.api(self.p, self.path, dict(self.req, amount=amount))
        self.assertEqual(result["available"], 0)
        self.ref = result["items"][0]["id"]
        self.action = f"{ADMIN}/{self.ref}/decision"
        self.decision = dict(
            action="approve", version=1, decision="Demande examinée et justifiée"
        )

    def sign(self, **kwargs):
        raw = json.dumps(
            dict(
                type="minprof.plan-refund.v1",
                status="success",
                currency="XOF",
                amount=1000,
                external_id="transaction1",
                request_id=str(self.payment.request_id),
                refund_id=self.ref,
                beneficiary=str(self.owner.pk),
                issued_at=now().isoformat(),
            )
            | kwargs
        ).encode()
        return json.dumps(
            dict(
                payload=b64encode(raw).decode(),
                signature=b64encode(self.key.sign(raw)).decode(),
            )
        ).encode()

    def test_bounds_and_approval(self):
        tests.api(self.other, self.path, status=404)
        tests.api(self.p, ADMIN, status=403)
        tests.api(self.p, self.path, dict(self.req, amount=5001), 409)
        self.request()
        tests.api(self.p, self.path, self.req, 409)
        tests.api(self.p, self.action, self.decision, 403)
        self.assertEqual(tests.api(self.admin, ADMIN)["items"][0]["id"], self.ref)
        with self.assertRaises(Failure):
            record_confirmation(self.sign())
        tests.api(self.admin, self.action, self.decision)
        tests.api(self.admin, self.action, self.decision, 409)
        for override in (
            dict(currency="EUR"),
            dict(amount=1200),
            dict(beneficiary=str(uuid4())),
            dict(issued_at=(now() - timedelta(days=2)).isoformat()),
        ):
            with self.assertRaises(Failure):
                record_confirmation(self.sign(**override))
        proof = self.sign()
        with patch.dict(
            os.environ,
            MINPROF_REFUND_PUBLIC_KEY=b64encode(
                Ed25519PrivateKey.generate().public_key().public_bytes_raw()
            ).decode(),
        ):
            with self.assertRaises(Failure):
                record_confirmation(proof)
        self.assertEqual(PlanRefund.objects.get().state, "approved")
        self.assertEqual(record_confirmation(proof).pk, record_confirmation(proof).pk)
        self.assertEqual(tests.api(self.p, self.path)["available"], 4000)
        self.item.refresh_from_db()
        self.assertIsNone(self.item.cancelled)

    def test_verified_credit_and_access(self):
        history = "me/plan-payments"
        self.assertEqual(
            tests.api(self.p, history)["items"][0]["enrollment"], str(self.item.pk)
        )
        self.assertEqual(tests.api(self.other, history)["items"], [])
        tests.api(self.admin, history, status=403)
        tests.api(self.p, history + "?page=0", status=422)
        self.request()
        path = f"{ADMIN}/{self.ref}/references"
        tests.api(self.p, path, status=403)
        tests.api(self.admin, path, status=404)
        tests.api(self.admin, self.action, self.decision)
        self.assertEqual(
            tests.api(self.admin, path)["request_id"], str(self.payment.request_id)
        )
        self.assertFalse(tests.api(self.p, "me/billing?kind=credit")["items"])
        record_confirmation(self.sign())
        tests.api(self.admin, path, status=404)
        result = tests.api(self.p, "me/billing")
        self.assertEqual(
            result["totals"], dict(count=2, receipts=5000, credits=1000, net=4000)
        )
        credit = tests.api(self.p, "me/billing?kind=credit")["items"][0]
        receipt = tests.api(self.p, "me/billing?kind=receipt")["items"][0]
        self.assertEqual(credit["original"], receipt["number"])
        self.assertEqual(credit["source"], "subscription")
        self.assertEqual(credit["kind"], "credit")
        export = "me/billing?export=pdf&number=" + credit["number"]
        tests.api(self.other, export, status=404)
        self.assertTrue(tests.api(self.p, export)["data"])
        for item, ref in ((receipt, "RECU26"), (credit, "AVOIR26")):
            body = dict(
                month=result["month"],
                number=item["number"],
                amount=item["amount"],
                checked=True,
                reference=ref,
                url="https://fne.dgi.gouv.ci/verification/" + ref,
            )
            tests.api(self.admin, "admin/fne", body)
        url = f"me/fne?month={result['month']}&number={credit['number']}"
        self.assertEqual(tests.api(self.p, url)["originalReference"], "RECU26")
        tests.api(self.other, url, status=404)

    def test_hour_limit_and_cancellation(self):
        self.rev.terms["hours"] = 5
        self.rev.save()
        tests.api(self.p, self.path, self.req, 409)
        self.request(5000)
        tests.api(self.admin, self.action, self.decision)
        record_confirmation(self.sign(amount=5000))
        self.item.refresh_from_db()
        self.assertIsNotNone(self.item.cancelled)
        self.assertEqual(tests.api(self.p, self.path)["available"], 0)

    def test_proof_command(self):
        from tempfile import NamedTemporaryFile
        from io import StringIO
        from django.core.management import call_command, CommandError

        self.request()
        tests.api(self.admin, self.action, self.decision)
        with NamedTemporaryFile() as proof:
            proof.write(self.sign(issued_at=(now() - timedelta(days=3)).isoformat()))
            proof.flush()
            with self.assertRaises(CommandError):
                call_command("confirm_plan_refund", proof.name, stdout=StringIO())
            self.assertEqual(PlanRefund.objects.get().state, "approved")
            proof.seek(0)
            proof.truncate()
            proof.write(self.sign())
            proof.flush()
            for _ in range(2):
                call_command("confirm_plan_refund", proof.name, stdout=StringIO())
        credits = tests.api(self.p, "me/billing?kind=credit")
        self.assertEqual(credits["totals"]["count"], 1)
        self.assertEqual(credits["totals"]["net"], -1000)

    def test_dry_run_validates_without_writes_or_notification(self):
        from tempfile import NamedTemporaryFile
        from io import StringIO
        from django.core.management import call_command, CommandError
        from django.db import connection
        from django.test.utils import CaptureQueriesContext

        self.request(5000)
        tests.api(self.admin, self.action, self.decision)
        with NamedTemporaryFile() as proof:

            def preview(evidence):
                proof.seek(0)
                proof.truncate()
                proof.write(evidence)
                proof.flush()
                return call_command(
                    "confirm_plan_refund", proof.name, "--dry-run", stdout=StringIO()
                )

            for invalid in (
                self.sign(amount=4999),
                self.sign(amount=5000, request_id=str(uuid4())),
                b"{}",
            ):
                with self.assertRaises(CommandError):
                    preview(invalid)
            evidence = self.sign(amount=5000)
            with patch("core.common.notify_inbox") as notify, CaptureQueriesContext(
                connection
            ) as queries:
                self.assertIn("Aucune modification", preview(evidence))
            notify.assert_not_called()
            self.assertFalse(
                any(
                    query["sql"]
                    .lstrip()
                    .upper()
                    .startswith(("INSERT", "UPDATE", "DELETE"))
                    for query in queries
                )
            )
            self.item.refresh_from_db()
            self.assertIsNone(self.item.cancelled)
            self.assertEqual(PlanRefund.objects.get().state, "approved")
            record_confirmation(evidence)
            self.assertIn("déjà été enregistrée", preview(evidence))

    def test_duplicate_external_reference_in_dry_run(self):
        self.request()
        tests.api(self.admin, self.action, self.decision)
        record_confirmation(self.sign())
        self.req["version"] = tests.api(self.p, self.path)["version"]
        self.request()
        tests.api(self.admin, self.action, self.decision)
        for preview in (True, False):
            with self.assertRaises(Failure):
                record_confirmation(self.sign(), dry_run=preview)
        self.assertEqual(PlanRefund.objects.filter(state="confirmed").count(), 1)

    def test_consumed(self):
        AllowanceUse.objects.create(
            enrollment=self.item, booking=self.booking, minutes=60
        )
        tests.api(self.p, self.path, self.req, 409)

    def test_decline_and_cross_registry(self):
        self.request()
        tests.api(self.admin, self.action, dict(self.decision, action="decline"))
        state = tests.api(self.p, self.path)
        self.assertEqual(state["available"], 5000)
        self.req["version"] = state["version"]
        self.request()
        tests.api(self.admin, self.action, self.decision)
        checkout = Checkout.objects.create(
            booking=self.booking,
            amount=5000,
            method="wave",
            state="success",
            request_id=uuid4(),
            next_check=now(),
        )
        Settlement.objects.create(
            checkout=checkout,
            amount=1000,
            external_hash=sha256(b"transaction1").hexdigest(),
            evidence_hash="other",
        )
        with self.assertRaises(Failure):
            record_confirmation(self.sign())
