"""A158, P144. Rattachement contrôlé et cloisonnement des pièces fiscales."""

from django.test import TransactionTestCase
from . import billing, fne, test_billing, tests
from .common import audit
from .fne_models import FiscalLink
from .models import Checkout, Event, Refund, Settlement


class FiscalTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        test_billing.BillingTests.setUp(self)
        audit(None, self.b.payment, self.b, self.owner)
        register = tests.api(self.p, billing.MINE)
        row = register["items"][0]
        self.month = register["month"]
        self.query = f"?month={self.month}&number={row['number']}"
        self.data = dict(
            month=self.month,
            number=row["number"],
            amount=row["amount"],
            reference="TEST-0001",
            url="https://www.fne.dgi.gouv.ci/verification/TEST-0001",
            checked=True,
        )

    def test_private_immutable_record(self):
        self.assertFalse(tests.api(self.p, fne.MINE + self.query)["linked"])
        tests.api(self.other, fne.MINE + self.query, status=404)
        tests.api(self.teacher, fne.MINE + self.query, status=403)
        tests.api(self.p, fne.ADMIN, self.data, 403)
        tests.api(self.admin, fne.ADMIN, self.data | {"checked": False}, 422)
        tests.api(self.admin, fne.ADMIN, self.data | {"amount": 1}, 409)
        linked = tests.api(self.admin, fne.ADMIN, self.data)
        self.assertTrue(linked["linked"])
        self.assertEqual(linked, tests.api(self.admin, fne.ADMIN, self.data))
        self.assertEqual(linked, tests.api(self.p, fne.MINE + self.query))
        tests.api(self.other, fne.MINE + self.query, status=404)
        tests.api(self.admin, fne.ADMIN, self.data | {"reference": "OTHER"}, 409)
        self.assertEqual(FiscalLink.objects.count(), 1)
        self.assertNotIn(self.data["reference"], FiscalLink.objects.get().encrypted)
        self.assertEqual(
            Event.objects.filter(
                action="Rattachement FNE après contrôle manuel"
            ).count(),
            1,
        )
        Checkout.objects.update(amount=5001)
        tests.api(self.p, fne.MINE + self.query, status=404)

    def test_official_origin_only(self):
        for url in (
            "http://fne.dgi.gouv.ci/path",
            "https://example.org/fne.dgi.gouv.ci",
            "https://fne.dgi.gouv.ci:443/path",
            "https://fne.dgi.gouv.ci@bad.example.org/abc",
            "https://fne.dgi.gouv.ci/",
            "https://fne.dgi.gouv.ci/path?next=a",
            "https://fne.dgi.gouv.ci/path?url=https%3A%2F%2Fexample.org",
            "https://fne.dgi.gouv.ci/path#test",
            "https://fne.dgi.gouv.ci/%2F%2Fabc",
        ):
            with self.subTest(url=url):
                tests.api(self.admin, fne.ADMIN, self.data | {"url": url}, 422)
        self.assertFalse(FiscalLink.objects.exists())

    def test_credit_requires_distinct_original(self):
        refund = Refund.objects.create(
            checkout=self.c, amount=1000, reason="Privé", state="confirmed"
        )
        Settlement.objects.create(
            checkout=self.c,
            refund=refund,
            amount=1000,
            external_hash="proof",
            evidence_hash="ref",
        )
        row = tests.api(self.p, billing.MINE + "?kind=credit")["items"][0]
        credit = self.data | {"number": row["number"], "amount": row["amount"]}
        tests.api(self.admin, fne.ADMIN, credit, 409)
        tests.api(self.admin, fne.ADMIN, self.data)
        tests.api(self.admin, fne.ADMIN, credit, 409)
        credit["reference"] = "TEST-0002"
        tests.api(self.admin, fne.ADMIN, credit, 409)
        credit["url"] = "https://fne.dgi.gouv.ci/verification/TEST-0002"
        doc = tests.api(self.admin, fne.ADMIN, credit)
        self.assertEqual(doc["originalReference"], self.data["reference"])
        self.assertEqual(doc["original"], self.data["number"])
