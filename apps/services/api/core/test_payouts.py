"""Contrôles des versements sans service externe."""

from base64 import b64encode
from io import StringIO
import json
import os
import tempfile
from unittest.mock import patch
from uuid import uuid4
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from django.core.management import call_command
from django.test import TransactionTestCase

from . import tests, test_settlements
from .common import now, Failure
from .models import Settlement, Event
from .payouts import confirm


def b64(value):
    return b64encode(value).decode()


class TeacherPayoutTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        self.key = Ed25519PrivateKey.generate()
        with patch.dict(os.environ, MINPROF_COMMISSION_BPS="1500"):
            test_settlements.SettlementFlows.setUp(self)
        test_settlements.SettlementFlows.enable_admin(self)
        self.enterContext(
            patch.dict(
                os.environ,
                MINPROF_PAYOUT_PUBLIC_KEY=b64(self.key.public_key().public_bytes_raw()),
            )
        )

    def signed(self, **changes):
        data = dict(
            type="minprof.teacher-payout.v1",
            status="success",
            currency="XOF",
            amount=4325,
            commission=675,
            request_id=str(self.c.request_id),
            beneficiary=str(self.b.tutor_id),
            external_id="partner-1",
            issued_at=now().isoformat(),
        )
        raw = json.dumps(data | changes).encode()
        return json.dumps(
            dict(payload=b64(raw), signature=b64(self.key.sign(raw)))
        ).encode()

    def test_existing_booking_retains_rate(self):
        from .geo import recheck

        quote = self.b.quote
        row = dict(id=str(quote.offer_id), price=quote.price | {"commissionBps": 300})
        with patch("core.geo.candidates", return_value=[row]):
            recheck(quote, self.b.start, self.b.pk)
            with self.assertRaises(Failure):
                recheck(quote, self.b.start)
            row["price"]["travel"] += 1
            with self.assertRaises(Failure):
                recheck(quote, self.b.start, self.b.pk)

    def test_protected_queue_and_snapshot(self):
        tests.api(self.p, "admin/payouts", status=403)
        tests.api(self.admin, "admin/payouts?page=1&page=2", status=422)
        row = tests.api(self.admin, "admin/payouts")["items"][0]
        self.assertEqual(
            (row["net"], row["commission"], row["rateBps"]), (4325, 675, 1500)
        )
        self.assertEqual(row["beneficiary"], str(self.b.tutor_id))
        self.assertTrue(
            Event.objects.filter(
                action="Consultation des références de reversement"
            ).exists()
        )
        q = self.b.quote
        del q.price["commissionBps"]
        q.save()
        self.assertEqual(
            tests.api(self.admin, "admin/payouts")["items"][0]["request"], ""
        )
        with self.assertRaises(Failure):
            confirm(self.signed())

    def test_signed_and_idempotent(self):
        proof = self.signed()
        with tempfile.NamedTemporaryFile() as f:
            f.write(proof)
            f.flush()
            call_command(
                "confirm_teacher_payout", f.name, "--dry-run", stdout=StringIO()
            )
            self.assertFalse(Settlement.objects.exists())
            call_command("confirm_teacher_payout", f.name, stdout=StringIO())
        confirm(proof)
        self.assertEqual(Settlement.objects.count(), 1)
        self.assertEqual(tests.api(self.admin, "admin/payouts")["total"], 0)
        self.assertEqual(Event.objects.filter(action="Versement confirmé").count(), 1)
        with self.assertRaises(Failure):
            confirm(self.signed(external_id="partner-2"))

    def test_reject_mismatch_and_pending(self):
        for changes in [
            dict(commission=674, amount=4326),
            dict(beneficiary=str(uuid4())),
            dict(currency="EUR"),
            dict(issued_at="2001-01-01T00:00:00+00:00"),
        ]:
            with self.assertRaises(Failure):
                confirm(self.signed(**changes))
        tampered = json.loads(self.signed())
        tampered["signature"] = b64(b"x" * 64)
        with self.assertRaises(Failure):
            confirm(json.dumps(tampered).encode())
        tests.api(self.p, self.path, self.payload)
        with self.assertRaises(Failure):
            confirm(self.signed(), dry_run=True)
        self.assertFalse(Settlement.objects.exists())

    def test_cross_check_dashboard_and_teacher_after_payment(self):
        queue = tests.api(self.admin, "admin/payouts")["items"][0]
        before = tests.api(self.admin, "admin/finance-monitor")
        self.assertEqual(before["payouts"]["amount"], queue["gross"])
        confirm(self.signed())
        after = tests.api(self.admin, "admin/finance-monitor")
        income = tests.api(self.teacher, "me/earnings")
        self.assertEqual(after["payouts"], {"count": 0, "amount": 0})
        for key in ("paid", "commission"):
            self.assertEqual(after[key], income[key])
        self.assertEqual(income["paid"] + income["commission"], queue["gross"])
        self.assertEqual(income["paid"], queue["net"])
        self.assertEqual(income["remaining"], 0)

    def test_no_mobile_admin_references(self):
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, "admin/payouts", status=403)
        self.assertFalse(
            Event.objects.filter(
                action="Consultation des références de reversement"
            ).exists()
        )

    def test_two_simultaneous_confirmations_credit_once(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        from django.db import connections

        gate = Barrier(2, timeout=15)
        proof = self.signed()

        def submit():
            try:
                gate.wait()
                return confirm(proof).pk
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            first, second = list(pool.map(lambda _: submit(), range(2)))
        self.assertEqual(first, second)
        self.assertEqual(Settlement.objects.count(), 1)
        self.assertEqual(Event.objects.filter(action="Versement confirmé").count(), 1)
