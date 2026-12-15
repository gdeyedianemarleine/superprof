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
    LessonExtension,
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

    def test_extension_summary_uses_only_accepted_free_minutes(self):
        from .weekly import WEEKLY_CREATED

        self.assertEqual(self.read("?flag=extension")["stats"]["total"], 0)
        self.b.state = "En cours"
        self.b.save(update_fields=["state"])
        row = LessonExtension.objects.create(booking=self.b, minutes=15)
        self.assertEqual(self.read()["stats"]["extensionPending"], 1)
        for state in ("pending", "declined", "withdrawn"):
            LessonExtension.objects.filter(pk=row.pk).update(state=state)
            stats = self.read("?flag=extension")["stats"]
            self.assertEqual(stats["extensionLessons"], 1)
            self.assertEqual(stats["extensionMinutes"], 0)
            self.assertEqual(self.read("?flag=extended")["stats"]["total"], 0)
        LessonExtension.objects.filter(pk=row.pk).update(state="accepted")
        audit(self.b.tutor, WEEKLY_CREATED, self.b)
        self.assertEqual(self.read("?flag=weekly")["stats"]["total"], 0)
        for _ in range(2):
            audit(self.b.quote.parent, WEEKLY_CREATED, self.b)
        response = self.read("?flag=extended")
        self.assertEqual(response["stats"]["weekly"], 1)
        self.assertEqual(response["stats"]["extensionAccepted"], 1)
        self.assertEqual(response["stats"]["extensionMinutes"], 15)
        self.assertEqual(response["items"][0]["duration"], 90)
        self.assertNotIn(WEEKLY_CREATED, str(response))
        self.assertNotIn(str(self.b.pk), str(response))
        self.assertEqual(
            self.read("?state=Termin%C3%A9e")["stats"]["extensionMinutes"], 0
        )
        Account.objects.filter(pk=self.b.tutor_id).update(fixture=False)
        self.assertEqual(self.read()["stats"]["extensionMinutes"], 0)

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


class ParentActivityTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.booking = Booking.objects.get()
        self.admin = tests.login(7, "admin")
        self.stamp = now()

    def test_no_parent_and_small_groups(self):
        from .insights import parent_activity

        empty = parent_activity(self.stamp, False)
        self.assertFalse(empty["hasParents"])
        Booking.objects.update(state="Terminée", closed=self.stamp)
        report = tests.api(self.admin, "admin/insights")["parentActivity"]
        self.assertTrue(report["hasParents"])
        self.assertEqual(report["threshold"], 5)
        self.assertIsNone(report["frequency"])
        self.assertIsNone(report["recency"])
        self.assertNotIn(self.booking.quote.parent.phone, str(report))
        self.assertNotIn(str(self.booking.quote.parent_id), str(report))

    def test_ages_and_recurrence(self):
        from .insights import parent_activity
        from unittest.mock import patch

        # Vérifier les bornes sur de petits jeux uniquement dans ce test.
        with patch("core.coverage.THRESHOLD", 1):
            for days, key in [
                (30, "recent"),
                (31, "occasional"),
                (90, "occasional"),
                (91, "inactive"),
            ]:
                Booking.objects.update(
                    state="Terminée", closed=self.stamp - timedelta(days=days)
                )
                data = parent_activity(self.stamp, True)
                self.assertEqual(data["recency"][key], 1)
                self.assertEqual(
                    data["frequency"], dict(empty=1, once=1, returning=0, regular=0)
                )
            Booking.objects.update(state="Annulée")
            self.assertEqual(parent_activity(self.stamp, True)["frequency"]["empty"], 2)
            Booking.objects.update(
                state="Terminée", closed=self.stamp + timedelta(days=1)
            )
            self.assertEqual(parent_activity(self.stamp, True)["frequency"]["empty"], 2)

    def test_large_never_attended_group_and_complementary_suppression(self):
        from .insights import parent_activity

        for n in range(4):
            Account.objects.create(
                roles=["parent"], fixture=True, phone=f"occurrence-{n}"
            )
        data = parent_activity(self.stamp, True)
        self.assertEqual(data["recency"]["empty"], 6)
        Booking.objects.update(state="Terminée", closed=self.stamp)
        data = parent_activity(self.stamp, True)
        self.assertIsNone(data["recency"])
        self.assertIsNone(data["frequency"])
