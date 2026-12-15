"""A001–020 : cohérence des indicateurs et confidentialité des exports."""

from base64 import b64decode
from datetime import timedelta
from io import BytesIO
from uuid import uuid4
from xml.etree.ElementTree import fromstring
from zipfile import ZipFile

from django.test import TransactionTestCase
from pypdf import PdfReader

from . import tests
from .common import now, audit
from .models import (
    Account,
    Booking,
    Checkout,
    ReviewModeration,
    SearchCoverage,
    Settlement,
)


class Insights(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.reserve()
        self.b = Booking.objects.get()
        self.b.closed = now()
        self.b.state = "Terminée"
        self.b.rating = 4
        self.b.save()

    def read(self, query="", status=200):
        return tests.api(self.admin, "admin/insights" + query, status=status)

    def test_scope(self):
        for client in (self.teacher, self.p, tests.login(3, "support")):
            for query in ("", "?export=pdf", "?export=xlsx"):
                tests.api(client, "admin/insights" + query, status=403)
        for query in (
            "?export=html",
            "?export=pdf&export=xlsx",
            "?start=2001-01-01",
            "?end=3000-10-22",
            "?start=bad",
            "?role=admin",
        ):
            self.read(query, 422)

    def test_period_and_privacy(self):
        Account.objects.create(phone="+2250700000088", roles=["parent"], fixture=False)
        response = self.read()
        self.assertEqual(response["live"]["parents"], 2)
        self.assertEqual(response["current"]["completed"], 1)
        self.assertEqual(response["current"]["pupils"], 1)
        self.assertEqual(response["current"]["conversion"], 100)
        self.assertEqual(response["current"]["satisfaction"], 4)
        self.assertIsNone(response["current"]["retention"])
        self.assertEqual(response["tutors"][0]["rating"], 4)
        self.assertNotIn(self.b.tutor.phone, str(response))
        self.assertNotIn(self.b.child.nickname, str(response))
        self.assertEqual(response["areas"], [])
        ReviewModeration.objects.create(booking=self.b)
        SearchCoverage.objects.filter(fixture=True).update(searches=6, eligible=True)
        response = self.read()
        self.assertIsNone(response["current"]["satisfaction"])
        self.assertIsNone(response["tutors"][0]["rating"])
        self.assertEqual(response["subjects"][0]["count"], 6)
        self.assertEqual(response["areas"][0]["count"], 6)
        Booking.objects.update(closed=now() - timedelta(days=31))
        response = self.read()
        self.assertEqual(response["previous"]["completed"], 1)
        self.assertEqual(response["current"]["completed"], 0)
        self.assertEqual(response["current"]["retention"], 0)

    def test_revenue_requires_evidence(self):
        self.b.payment = "Confirmé par Jèko"
        self.b.save()
        checkout = Checkout.objects.create(
            booking=self.b,
            method="wave",
            request_id=uuid4(),
            state="success",
            amount=self.b.quote.price["total"],
            next_check=now(),
        )
        Settlement.objects.create(
            checkout=checkout,
            amount=2000,
            commission=100,
            external_hash="h1",
            evidence_hash="h2",
        )
        self.assertEqual(self.read()["series"], [])
        audit(None, self.b.payment, self.b, self.b.quote.parent)
        response = self.read()
        self.assertEqual(response["current"]["commissions"], 100)
        self.assertEqual(response["revenue"], dict(day=100, month=100, year=100))
        self.assertEqual(response["series"][0]["amount"], 100)

    def test_export_formats(self):
        xlsx = b64decode(self.read("?export=xlsx")["content"])
        with ZipFile(BytesIO(xlsx)) as book:
            self.assertIsNone(book.testzip())
            for path in book.namelist():
                fromstring(book.read(path))
            sheet = book.read("xl/worksheets/sheet1.xml").decode()
            self.assertIn("Cours terminés", sheet)
            self.assertNotIn(self.b.tutor.phone, sheet)
        pdf = PdfReader(BytesIO(b64decode(self.read("?export=pdf")["content"])))
        text = pdf.pages[0].extract_text()
        self.assertIn("Cours terminés", text)
        self.assertNotIn(self.b.tutor.phone, text)


class ReservationSupervision(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.reserve()
        self.b = Booking.objects.get()

    def read(self, query="", status=200):
        return tests.api(self.admin, "admin/reservations" + query, status=status)

    def test_read_only_and_private_history(self):
        tests.api(self.p, "admin/reservations", status=403)
        tests.api(self.teacher, "admin/reservations", status=403)
        for query in (
            "?page=0",
            "?flag=invalid",
            "?state=secret",
            "?flag=absence&flag=delay",
            "?subject=absent",
            "?end=9999-12-31",
            "?start=invalid",
        ):
            self.read(query, 422)
        self.assertEqual(self.read("?flag=delay")["items"], [])
        audit(self.b.tutor, "delay", self.b)
        audit(self.b.tutor, "message confidentiel", self.b)
        response = self.read("?flag=delay")
        self.assertEqual(response["stats"]["pending"], 1)
        self.assertEqual(
            response["items"][0]["history"][-1]["action"], "Retard annoncé"
        )
        self.assertEqual(response["items"][0]["duration"], 90)
        for secret in (
            str(self.b.pk),
            self.b.tutor.phone,
            self.b.tutor.name,
            self.b.child.nickname,
            "message confidentiel",
        ):
            self.assertNotIn(secret, str(response))
        self.assertEqual(self.read("?flag=package")["items"], [])
        self.assertEqual(self.read("?flag=online")["items"], [])
        Account.objects.filter(pk=self.b.tutor_id).update(fixture=False)
        self.assertEqual(self.read()["stats"]["total"], 0)
