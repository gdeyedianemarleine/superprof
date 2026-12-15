"""Un seul décompte par bilan validé, y compris avec plusieurs sessions."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from uuid import uuid4
from unittest.mock import patch

from django.db import connections
from django.test import TransactionTestCase
from django.utils import timezone

from . import packages, test_supervision as base
from .common import audit, now
from .settlements import VerifiedProof, record_confirmation
from .models import (
    Booking,
    Checkout,
    LessonPackage,
    PackageUse,
    Quote,
    Refund,
    Account,
    Session,
)


class Tracking(TransactionTestCase):
    request = base.Supervision.request
    connect = base.Supervision.connect
    quote_data = base.Supervision.quote_data
    reserve = base.Supervision.reserve
    act = base.Supervision.act
    finish = base.Supervision.finish
    url = "me/packages"

    def setUp(self):
        base.Supervision.setUp(self)
        self.today = timezone.localdate()
        self.form = dict(
            child=self.child["id"],
            subject=self.filters["subject"],
            quota=1,
            start=self.today.isoformat(),
            end=(self.today + timedelta(days=30)).isoformat(),
        )

    def read(self):
        return self.request(self.p, self.url)["items"][0]

    def test_owner_only_and_idempotent(self):
        row = self.request(self.p, self.url, self.form)
        self.assertEqual(row, self.request(self.p, self.url, self.form))
        self.assertEqual(row, self.read())
        self.assertEqual(self.request(self.other, self.url)["items"], [])
        self.request(self.other, self.url, self.form, 404)
        for actor in (self.t, self.connect(7, "admin")):
            self.request(actor, self.url, status=403)
            self.request(actor, self.url, self.form, 403)
        path = self.url + "/" + row["id"] + "/close"
        self.request(self.other, path, {}, 404)
        self.assertEqual(self.request(self.p, path, {})["status"], "closed")
        self.request(self.p, path, {})
        self.finish(False)
        self.assertEqual(self.read()["used"], 0)
        self.assertFalse(PackageUse.objects.exists())

    def test_dates_closure_and_conflicts(self):
        for form in [
            dict(child="invalid"),
            dict(quota=True),
            dict(quota=0),
            dict(quota=101),
            dict(subject="Inconnue"),
            dict(price=1000),
            dict(start=(self.today - timedelta(days=1)).isoformat()),
            dict(end=(self.today + timedelta(days=366)).isoformat()),
        ]:
            self.request(self.p, self.url, self.form | form, 422)
        upcoming = self.form | dict(start=self.form["end"])
        row = self.request(self.p, self.url, upcoming)
        self.assertEqual(row["status"], "upcoming")
        self.request(self.p, self.url, self.form, 409)
        self.finish(False)
        self.assertEqual(self.read()["used"], 0)
        with patch("core.packages.now", return_value=now() + timedelta(days=32)):
            self.assertEqual(self.read()["status"], "expired")
            self.request(self.p, self.url + "/" + row["id"] + "/close", {}, 409)

    def test_only_parent_validation_and_integral_refund(self):
        self.request(self.p, self.url, self.form)
        self.finish(False)
        booking = Booking.objects.get()
        self.assertEqual(self.read()["status"], "exhausted")
        self.assertFalse(packages.consume(booking))
        self.assertEqual(PackageUse.objects.count(), 1)
        self.assertFalse(packages.restore(booking))
        checkout = Checkout.objects.create(
            booking=booking,
            state="success",
            request_id=uuid4(),
            amount=5000,
            method="wave",
            next_check=now(),
        )
        owner = booking.quote.parent
        Account.objects.filter(pk__in=[owner.pk, booking.tutor_id]).update(
            fixture=False
        )
        Session.objects.filter(owner=owner).update(sms_verified=True)
        booking.payment = "Confirmé par Jèko"
        booking.save(update_fields=["payment"])
        audit(None, booking.payment, booking, owner)
        path = f"payments/{booking.pk}/refunds"
        for amount in (1000, 4000):
            checkout.refresh_from_db()
            self.request(
                self.p,
                path,
                dict(
                    amount=amount,
                    reason="La durée du cours a été raccourcie.",
                    version=checkout.version,
                ),
            )
            refund = Refund.objects.get(checkout=checkout, amount=amount)
            self.assertFalse(packages.restore(booking))
            self.assertEqual(self.read()["remaining"], 0)
            proof = VerifiedProof(
                request_id=checkout.request_id,
                beneficiary=owner.pk,
                external_id=uuid4().hex,
                status="success",
                currency="XOF",
                amount=amount,
                refund_id=refund.pk,
            )
            for _ in range(2):
                record_confirmation(proof.external_id.encode(), verify=lambda _: proof)
            self.assertEqual(self.read()["remaining"], int(amount == 4000))
        self.assertFalse(packages.restore(booking))
        self.assertFalse(packages.consume(booking))
        row = self.read()
        self.assertEqual((row["used"], row["remaining"], row["restored"]), (0, 1, 1))

    def race(self, run):
        barrier = Barrier(2, timeout=10)

        def worker(index):
            try:
                barrier.wait()
                return run(index)
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            return list(pool.map(worker, range(2)))

    def test_concurrent_creation(self):
        clients = [self.p, self.connect(0, "parent")]
        rows = self.race(lambda i: self.request(clients[i], self.url, self.form))
        self.assertEqual(rows[0], rows[1])
        self.assertEqual(LessonPackage.objects.count(), 1)

    def test_two_finishes_one_unit_left(self):
        self.request(self.p, self.url, self.form)
        self.reserve()
        first = Booking.objects.get()
        first.state = "À valider"
        first.save()
        quote = Quote.objects.get(pk=first.quote_id)
        quote.pk = uuid4()
        quote.start += timedelta(days=1)
        quote.save(force_insert=True)
        second = Booking.objects.create(
            quote=quote,
            child=first.child,
            tutor=first.tutor,
            start=quote.start,
            deadline=quote.start,
            state="À valider",
        )
        clients = [self.p, self.connect(0, "parent")]

        def submit(i):
            booking = [first, second][i]
            return self.request(
                clients[i],
                f"bookings/{booking.pk}/actions",
                dict(action="finish", version=booking.version),
            )

        self.race(submit)
        self.assertEqual(Booking.objects.filter(state="Terminée").count(), 2)
        self.assertEqual(PackageUse.objects.count(), 1)
        self.assertEqual(self.read()["remaining"], 0)
