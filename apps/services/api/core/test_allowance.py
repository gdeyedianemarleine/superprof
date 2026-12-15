from copy import copy
from threading import Barrier
from datetime import timedelta
from uuid import uuid4
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from django.test import TransactionTestCase, Client
from django.db import connections
from . import tests
from .allowance import COVERED
from .allowance_models import AllowanceUse
from .common import audit, now
from .models import Account, Booking, Checkout, Child, Session, Ticket
from .plan_models import Enrollment, Plan, PlanRevision, PlanPayment

ROOT = "me/allowance"


class HourTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.b = Booking.objects.get()
        owner = self.b.quote.parent
        stamp = now()
        self.b.start = stamp - timedelta(hours=3)
        self.b.closed = stamp - timedelta(hours=1)
        self.b.state = "Terminée"
        self.b.save()
        self.revision = PlanRevision.objects.create(
            plan=Plan.objects.create(), terms=dict(hours=2, children=1, name="Soutien")
        )
        self.entry = Enrollment.objects.create(
            owner=owner,
            revision=self.revision,
            mode="paid",
            quote=15000,
            expires=stamp + timedelta(days=10),
        )
        PlanPayment.objects.create(
            enrollment=self.entry,
            state="paid",
            paid_at=stamp - timedelta(days=2),
            next_check=stamp,
            method="wave",
            request_id=uuid4(),
            amount=15000,
        )
        audit(None, "Abonnement confirmé par Jèko", self.entry, owner)
        self.data = dict(
            booking=str(self.b.pk),
            version=self.b.version,
            enrollment=str(self.entry.pk),
            minutes=90,
        )

    def test_scope_and_balance(self):
        tests.api(self.teacher, ROOT, status=403)
        tests.api(self.other, ROOT, self.data, 409)
        tests.api(self.p, ROOT, dict(self.data, minutes=60), 409)
        tests.api(self.p, ROOT, dict(self.data, version=100), 409)
        self.revision.terms["hours"] = 1
        self.revision.save()
        tests.api(self.p, ROOT, self.data, 409)
        self.assertEqual(tests.api(self.p, ROOT)["items"], [])
        self.revision.terms["hours"] = 2
        self.revision.save()
        self.assertEqual(
            tests.api(self.p, ROOT, self.data), dict(used=90, remaining=30)
        )
        self.b.refresh_from_db()
        self.assertEqual(self.b.payment, COVERED)
        record = tests.api(self.p, "bookings")[0]
        self.assertEqual(record["settlement"], "allowance")
        self.assertFalse(record["online_eligible"])
        self.assertTrue(tests.api(self.p, ROOT)["items"][0]["applied"])
        self.assertFalse(Checkout.objects.exists())

    def test_paid_unverified_disputed_outside(self):
        payment = self.entry.payment
        payment.amount += 1
        payment.save()
        self.assertFalse(tests.api(self.p, ROOT)["active"])
        payment.amount -= 1
        payment.save()
        for change in [
            dict(payment="Déclaré payé"),
            dict(start=now() - timedelta(days=4)),
            dict(state="Annulée"),
        ]:
            Booking.objects.update(**change)
            tests.api(self.p, ROOT, self.data, 404)
            self.b.save()
        ticket = Ticket.objects.create(booking=self.b, author=self.entry.owner)
        tests.api(self.p, ROOT, self.data, 404)
        ticket.delete()
        Checkout.objects.create(
            booking=self.b, amount=5000, method="wave", next_check=now()
        )
        tests.api(self.p, ROOT, self.data, 404)
        self.assertFalse(AllowanceUse.objects.exists())

    def test_refund_blocks_hours_and_other_children_stay_private(self):
        row = self.entry.payment.refunds.create(amount=self.entry.quote, reason="test")
        self.assertFalse(tests.api(self.p, ROOT)["active"])
        tests.api(self.p, ROOT, self.data, 409)
        row.state = "declined"
        row.save()
        self.assertTrue(tests.api(self.p, ROOT)["active"])
        self.b.child.owner = Account.objects.exclude(pk=self.entry.owner_id).first()
        self.b.child.save()
        tests.api(self.p, ROOT, self.data, 404)
        self.assertFalse(tests.api(self.p, ROOT)["items"])

    def test_hour_use_excludes_direct_and_jeko_payment(self):
        tests.api(self.p, ROOT, self.data)
        self.b.refresh_from_db()
        tests.api(
            self.p,
            f"bookings/{self.b.pk}/actions",
            dict(action="paid", version=self.b.version),
            409,
        )
        with patch("core.checkout.allowed", return_value=True):
            tests.api(
                self.p,
                f"payments/{self.b.pk}/jeko",
                dict(method="wave", version=self.b.version, confirm=True),
                409,
            )
        self.assertFalse(Checkout.objects.exists())
        self.assertEqual(AllowanceUse.objects.count(), 1)

    def race(self, first, second):
        ready = Barrier(2, timeout=15)

        def send(request):
            client = Client()
            client.cookies.update(self.p.cookies)
            path, data = request
            try:
                ready.wait()
                return client.post(
                    "/api/v1/" + path,
                    data,
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(2) as pool:
            return sorted(pool.map(send, [first, second]))

    def test_same_lesson_once(self):
        request = (ROOT, self.data)
        self.assertEqual(self.race(request, request), [200, 404])
        self.assertEqual(AllowanceUse.objects.count(), 1)

    def test_refund_or_hours_exclusive(self):
        request = (
            f"me/plans/{self.entry.pk}/refunds",
            dict(
                version=1, reason="Interruption de la formule", amount=self.entry.quote
            ),
        )
        self.assertEqual(self.race((ROOT, self.data), request), [200, 409])
        debits = AllowanceUse.objects.count()
        refunds = self.entry.payment.refunds.filter(state="pending").count()
        self.assertEqual(debits + refunds, 1)
        self.b.refresh_from_db()
        self.assertEqual(self.b.payment, COVERED if debits else "")
        self.assertEqual(tests.api(self.p, request[0])["available"], 0)
        result = tests.api(self.p, ROOT)
        self.assertEqual(result["active"], bool(debits))
        self.assertEqual(result["used"], 90 * debits)

    def other_session(self, child):
        quote = copy(self.b.quote)
        quote.pk = uuid4()
        quote.start = self.b.start - timedelta(hours=5)
        quote.learner = child
        quote.save(force_insert=True)
        extra = Booking.objects.create(
            quote=quote,
            tutor=self.b.tutor,
            child=child,
            start=quote.start,
            closed=quote.start + timedelta(minutes=90),
            deadline=self.b.deadline,
            state="Terminée",
        )
        return dict(self.data, booking=str(extra.pk), version=extra.version)

    def test_concurrent_distinct_lessons_cannot_overdraw(self):
        other = self.other_session(self.b.child)
        self.assertEqual(self.race((ROOT, self.data), (ROOT, other)), [200, 409])
        self.assertEqual(AllowanceUse.objects.count(), 1)
        self.assertEqual(tests.api(self.p, ROOT)["remaining"], 30)

    def test_child_limit_is_not_a_lesson_limit(self):
        self.revision.terms["hours"] = 6
        self.revision.save()
        sibling = Child.objects.create(
            owner=self.entry.owner, nickname="Autre élève", grade="3e"
        )
        other = self.other_session(sibling)
        again = self.other_session(self.b.child)
        tests.api(self.p, ROOT, self.data)
        tests.api(self.p, ROOT, other, 404)
        self.assertEqual(tests.api(self.p, ROOT, again)["remaining"], 180)

    def test_expires_before_imputation(self):
        self.entry.expires = now() - timedelta(seconds=1)
        self.entry.save()
        tests.api(self.p, ROOT, self.data, 409)
        self.assertFalse(AllowanceUse.objects.exists())
