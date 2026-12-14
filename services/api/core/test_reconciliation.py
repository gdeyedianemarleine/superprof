"""Rapprochement financier en lecture seule, sans appel marchand."""

from datetime import timedelta
from uuid import uuid4
from unittest.mock import patch

from django.test import TransactionTestCase

from . import tests, test_finance
from .common import audit
from .models import Account, Checkout, Event, Session, Ticket
from .reconciliation import payments, period

PATH = "admin/reconciliation"
HEADER = "reference,amount,currency\r\n"


def ref(row):
    return "MP-" + row.pk.hex.upper()


class Reconciliation(TransactionTestCase):
    reserve = tests.Pilot.reserve
    make = test_finance.Finance.make

    def setUp(self):
        test_finance.Finance.setUp(self)
        day = self.today.date().isoformat()
        self.payload = dict(start=day, end=day, csv=HEADER)
        self.enterContext(
            patch(
                "core.jeko._request", side_effect=AssertionError("Aucun appel marchand")
            )
        )

    def checkout(self, state="success", amount=5000, event=True):
        b = self.make("Confirmé par Jèko")
        if event:
            audit(None, b.payment, b, self.parent)
        return Checkout.objects.create(
            booking=b,
            method="wave",
            state=state,
            amount=amount,
            request_id=uuid4(),
            next_check=self.today,
            redirect="privé",
        )

    def read(self, **fields):
        return tests.api(self.admin, PATH, self.payload | fields)

    def test_matches_aliases_and_individual_anomalies(self):
        paid, duplicate, mismatch, absent = [self.checkout() for _ in range(4)]
        unknown = uuid4()
        data = (
            "\ufeff" + HEADER + f'"{paid.pk}","5000","XOF"\r\n'
            f"{duplicate.pk},5000,XOF\n{ref(duplicate)},5000,XOF\n"
            f"{mismatch.pk},4900,XOF\n{unknown},5000,XOF\n,5000,XOF"
        )
        count = Event.objects.count()
        result = self.read(csv=data)
        self.assertEqual(
            (result["rows"], result["matched"], result["verified"]), (6, 1, 4)
        )
        items = result["items"]
        self.assertEqual(
            [i["issue"] for i in items],
            [
                "duplicate",
                "duplicate",
                "amount_mismatch",
                "missing_local",
                "missing_reference",
                "missing_statement",
            ],
        )
        self.assertEqual([i["line"] for i in items], [3, 4, 5, 6, 7, None])
        self.assertEqual(items[0]["reference"], items[1]["reference"])
        self.assertEqual((items[2]["expected"], items[2]["received"]), (5000, 4900))
        self.assertEqual(items[-1]["reference"], ref(absent))
        self.assertIsNone(items[-1]["received"])
        self.assertIsNone(items[3]["expected"])
        self.assertEqual(result, self.read(csv=data))
        self.assertEqual(Event.objects.count(), count)
        self.assertEqual(Checkout.objects.filter(state="success").count(), 4)
        for secret in (
            "privé",
            str(paid.request_id),
            self.parent.name,
            self.parent.phone,
            str(paid.booking_id),
            self.b.child.nickname,
        ):
            self.assertNotIn(secret, str(result))

    def test_only_verified_in_period_abidjan(self):
        paid = self.checkout()
        Ticket.objects.create(
            booking=paid.booking, author=self.parent, reason="À examiner"
        )
        self.checkout(state="pending")
        self.checkout(event=False)
        self.checkout(amount=4999)
        Checkout.objects.filter(pk=self.checkout().pk).update(request_id=None)
        first, stop = period(self.payload)
        for time in [first - timedelta(seconds=1), stop]:
            Event.objects.filter(resource=self.checkout().booking_id).update(
                created=time
            )
        Event.objects.filter(resource=paid.booking_id).update(created=first)
        with self.assertNumQueries(1):
            self.assertEqual(payments(True, first, stop), {ref(paid): 5000})
        self.assertEqual(self.read()["items"][0]["reference"], ref(paid))

    def test_access_and_scope(self):
        paid = self.checkout()
        for client in (
            self.p,
            self.teacher,
            tests.login(3, "support"),
            tests.login(2, "verifier"),
        ):
            tests.api(client, PATH, self.payload, 403)
        Account.objects.filter(pk=self.parent.pk).update(fixture=False)
        self.assertEqual(self.read()["verified"], 0)
        Account.objects.filter(pk=paid.booking.tutor_id).update(fixture=False)
        self.assertEqual(self.read()["verified"], 0)
        Account.objects.filter(roles=["admin"]).update(fixture=False)
        tests.api(self.admin, PATH, self.payload, 403)
        Session.objects.filter(role="admin").update(sms_verified=True)
        with patch("core.sms.gateway_configured", return_value=True):
            result = self.read()
        self.assertFalse(result["fixture"])
        self.assertEqual(result["verified"], 1)

    def test_strict_csv_and_date_bounds(self):
        row = f"{uuid4()},5000,XOF\n"
        for override in [
            dict(csv=""),
            dict(csv=None),
            dict(csv="nom,telephone,prix\n"),
            dict(csv=HEADER + "=HYPERLINK,123,XOF"),
            dict(csv=HEADER + '",123,XOF'),
            dict(csv=HEADER + row.replace("5000", "-1")),
            dict(csv=HEADER + row.replace("5000", "0")),
            dict(csv=HEADER + row.replace("5000", "1e4")),
            dict(csv=HEADER + row.replace("XOF", "EUR")),
            dict(csv=HEADER + row.replace("XOF", "XOF,secret")),
            dict(csv=HEADER + row * 2001),
            dict(csv="é" * 128001),
            dict(extra=True),
            dict(start="2026-02-29"),
            dict(start="2026-03-01", end="2026-02-28"),
            dict(start="2026-01-01", end="2026-02-01"),
        ]:
            error = tests.api(self.admin, PATH, self.payload | override, 422)
            self.assertNotIn("HYPERLINK", str(error))
            self.assertNotIn("secret", str(error))
        self.assertEqual(self.read(start="2026-01-01", end="2026-01-31")["rows"], 0)
