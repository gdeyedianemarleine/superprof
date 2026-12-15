"""Remboursements et versements. Aucune connexion à une passerelle réelle."""

from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

from django.db import connections
from django.test import TransactionTestCase, override_settings

from . import tests, packages
from .common import Failure, audit, now
from .package_models import LessonPackage, PackageUse
from .models import Event
from .models import Account, Booking, Checkout, Refund, Session, Settlement, Ticket
from .settlements import VerifiedProof, record_confirmation

REASON = "La séance a été écourtée."
EARNINGS = "me/earnings"


@override_settings(
    CACHES={
        "default": {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "settlements-test",
        }
    }
)
class SettlementFlows(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.enterContext(
            patch(
                "core.jeko._request",
                side_effect=AssertionError("Appel marchand interdit"),
            )
        )
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.reserve()
        self.b = Booking.objects.get()
        self.b.state = "Terminée"
        self.b.payment = "Confirmé par Jèko"
        self.b.save()
        self.path = f"payments/{self.b.pk}/refunds"
        self.owner = self.b.quote.parent
        self.admin = tests.login(7, "admin")
        self.second = tests.login(0, "parent")
        Account.objects.filter(pk__in=[self.owner.pk, self.b.tutor_id]).update(
            fixture=False
        )
        Session.objects.filter(owner=self.owner).update(sms_verified=True)
        self.c = Checkout.objects.create(
            booking=self.b,
            state="success",
            request_id=uuid4(),
            method="wave",
            amount=5000,
            next_check=now(),
        )
        audit(None, self.b.payment, self.b, self.owner)
        self.payload = dict(amount=3000, reason=REASON, version=1)
        self.proof = VerifiedProof(
            request_id=self.c.request_id,
            beneficiary=self.b.tutor_id,
            external_id="receipt-1",
            currency="XOF",
            status="success",
            amount=1500,
            commission=500,
        )

    def post(self, **kw):
        proof = replace(self.proof, **kw)
        return record_confirmation(
            proof.external_id.encode(), verify=lambda data: proof
        )

    def enable_admin(self):
        Account.objects.filter(roles=["admin"]).update(fixture=False)
        Session.objects.filter(role="admin").update(sms_verified=True)

    def test_decline_and_scope(self):
        response = tests.api(self.p, self.path, self.payload)
        item = Refund.objects.get()
        self.assertNotIn(REASON, item.reason)
        self.assertEqual(response["available"], 2000)
        self.assertEqual(response["items"][0]["state"], "pending")
        self.assertEqual(tests.api(self.admin, "admin/refunds")["total"], 0)
        path = f"admin/refunds/{item.pk}/decline"
        payload = dict(version=1, decision="La séance a été réalisée intégralement.")
        tests.api(self.admin, path, payload, 404)
        self.enable_admin()
        summary = tests.api(self.admin, "admin/refunds?page=1")
        self.assertEqual(summary["total"], 1)
        self.assertEqual(summary["items"][0]["reason"], REASON)
        self.assertNotIn(self.owner.phone, str(summary))
        tests.api(self.p, path, payload, 403)
        tests.api(self.admin, path, payload | dict(state="confirmed"), 422)
        tests.api(self.admin, path, payload | dict(decision="trop bref"), 422)
        tests.api(self.admin, path, payload)
        tests.api(self.admin, path, payload, 409)
        response = tests.api(self.p, self.path)
        self.assertEqual(response["available"], 5000)
        self.assertEqual(response["items"][0]["decision"], payload["decision"])
        history = tests.api(self.admin, "admin/refunds?state=declined")
        self.assertEqual(history["amount"], 3000)
        self.assertEqual(history["items"][0]["decision"], payload["decision"])
        self.assertEqual(tests.api(self.admin, "admin/refunds")["amount"], 0)
        tests.api(self.p, "admin/refunds?state=declined", status=403)
        tests.api(self.admin, "admin/refunds?state=all", status=422)
        tests.api(self.admin, "admin/refunds?state=pending&state=declined", status=422)
        self.assertFalse(Settlement.objects.exists())
        with self.assertRaises(Failure):
            self.post(
                refund_id=item.pk, beneficiary=self.owner.pk, amount=3000, commission=0
            )

    def test_no_unauthorized_capture(self):
        tests.api(self.teacher, self.path, self.payload, 403)
        tests.api(self.other, self.path, self.payload, 403)
        tests.api(self.p, EARNINGS, status=403)
        tests.api(self.teacher, "admin/refunds", status=403)
        for change in (
            dict(amount=True),
            dict(amount=0),
            dict(amount=-1),
            dict(amount=1.5),
            dict(reason="Contact 0700000001"),
            dict(state="confirmed"),
        ):
            tests.api(self.p, self.path, self.payload | change, 422)
        tests.api(self.p, self.path, self.payload | dict(amount=5001), 409)
        Checkout.objects.update(state="pending")
        tests.api(self.p, self.path, self.payload, 404)
        self.assertEqual(tests.api(self.teacher, EARNINGS)["gross"], 0)
        Checkout.objects.update(state="success", amount=6000)
        tests.api(self.p, self.path, self.payload, 404)
        self.assertFalse(Refund.objects.exists())

    def test_proof_binding_and_balance(self):
        for change in (
            dict(beneficiary=uuid4()),
            dict(request_id=uuid4()),
            dict(status="pending"),
            dict(currency="EUR"),
            dict(amount=0),
            dict(amount=4501),
        ):
            with self.assertRaises(Failure):
                self.post(**change)
        with self.assertRaises(Failure):
            record_confirmation(b"x", verify=lambda _: None)
        tests.api(self.p, self.path, self.payload)
        with self.assertRaises(Failure):
            self.post()
        refund = Refund.objects.get()
        proof = dict(
            refund_id=refund.pk,
            amount=3000,
            beneficiary=self.owner.pk,
            commission=0,
            external_id="refund-1",
        )
        with self.assertRaises(Failure):
            self.post(**(proof | dict(amount=2000)))
        entry = self.post(**proof)
        self.enable_admin()
        history = tests.api(self.admin, "admin/refunds?state=confirmed")
        self.assertEqual(history["amount"], 3000)
        self.assertEqual(history["state"], "confirmed")
        self.assertEqual(entry.pk, self.post(**proof).pk)
        with self.assertRaises(Failure):
            self.post(external_id="refund-1")
        original = self.post()
        self.assertEqual(original.pk, self.post().pk)
        with self.assertRaises(Failure):
            self.post(external_id="another")
        totals = tests.api(self.teacher, EARNINGS)
        self.assertEqual(
            totals,
            dict(
                gross=5000,
                confirmed=1,
                paid=1500,
                commission=500,
                remaining=0,
                disputed=0,
                refunded=3000,
                pending=0,
                currency="XOF",
            ),
        )
        self.assertEqual(tests.api(self.p, self.path)["available"], 0)
        self.assertEqual(Settlement.objects.count(), 2)
        self.assertNotIn("receipt-1", original.external_hash)
        with self.assertRaises(ValueError):
            original.save()

    def test_pending_funds_and_dispute(self):
        Ticket.objects.create(booking=self.b, author=self.owner, reason="Litige")
        self.assertEqual(tests.api(self.teacher, EARNINGS)["disputed"], 5000)
        with self.assertRaises(Failure):
            self.post()
        tests.api(self.p, self.path, self.payload)
        tests.api(self.p, self.path, self.payload | dict(amount=2001, version=2), 409)
        summary = tests.api(self.teacher, EARNINGS)
        self.assertEqual(
            (summary["disputed"], summary["pending"], summary["paid"]), (2000, 3000, 0)
        )
        tests.api(self.p, self.path, self.payload | dict(amount=2000, version=2))
        with patch("core.packages.restore") as restore:
            for n, refund in enumerate(Refund.objects.order_by("created")):
                self.post(
                    refund_id=refund.pk,
                    beneficiary=self.owner.pk,
                    amount=refund.amount,
                    commission=0,
                    external_id=f"refund-{n}",
                )
                self.assertEqual(restore.call_count, n)
        self.assertEqual(tests.api(self.teacher, EARNINGS)["refunded"], 5000)

    def test_package_restored_only_once_after_full_confirmation(self):
        day = self.b.start.date()
        package = LessonPackage.objects.create(
            child=self.b.child,
            subject=self.b.quote.filters["subject"],
            start=day,
            end=day,
            quota=2,
        )
        self.assertTrue(packages.consume(self.b))
        usage = PackageUse.objects.get(booking=self.b)
        tests.api(self.p, self.path, self.payload)
        tests.api(self.p, self.path, self.payload | dict(amount=2000, version=2))
        self.assertFalse(packages.restore(self.b))
        for n, item in enumerate(Refund.objects.order_by("created")):
            attrs = dict(
                refund_id=item.pk,
                beneficiary=self.owner.pk,
                amount=item.amount,
                commission=0,
                external_id=f"external-{n}",
            )
            self.post(**attrs)
            self.post(**attrs)
            usage.refresh_from_db()
            self.assertEqual(usage.restored is not None, n == 1)
        self.assertFalse(packages.restore(self.b))
        self.assertEqual(
            Event.objects.filter(
                resource=package.pk, action="Unité de suivi restituée"
            ).count(),
            1,
        )
        self.assertEqual(package.uses.filter(restored=None).count(), 0)

    def test_concurrent_requests(self):
        gate = Barrier(2, timeout=15)

        def post(client):
            try:
                gate.wait()
                return client.post(
                    "/api/v1/" + self.path,
                    self.payload,
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(post, [self.p, self.second])), [200, 409])
        self.assertEqual(Refund.objects.count(), 1)
        self.assertEqual(tests.api(self.p, self.path)["available"], 2000)
