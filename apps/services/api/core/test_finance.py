"""Finances administratives sans données personnelles ni doubles comptes."""

from datetime import timedelta
from uuid import uuid4
from unittest.mock import patch

from django.test import TransactionTestCase

from . import tests
from .common import audit, now
from .models import (
    Account,
    Booking,
    Checkout,
    PrivacyRequest,
    Quote,
    ReviewModeration,
    Session,
    Ticket,
)


class Finance(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.reserve()
        self.b = Booking.objects.get()
        self.today = now()
        self.b.closed = self.today
        self.b.state = "Terminée"
        self.b.save()
        self.parent = self.b.quote.parent

    def make(self, payment="", state="Terminée", when=None):
        quote = Quote.objects.get(pk=self.b.quote_id)
        quote.pk = uuid4()
        quote.save(force_insert=True)
        return Booking.objects.create(
            quote=quote,
            child=self.b.child,
            tutor=self.b.tutor,
            state=state,
            payment=payment,
            start=self.b.start,
            deadline=self.b.deadline,
            closed=when or self.today,
        )

    def read(self, query="", status=200):
        return tests.api(self.admin, "admin/finance" + query, status=status)

    def test_teacher_dispute_matches_admin_without_case_details(self):
        Booking.objects.filter(pk=self.b.pk).update(payment="Réception confirmée")
        self.assertEqual(
            tests.api(self.teacher, "bookings")[0]["settlement"], "confirmed"
        )
        Ticket.objects.create(booking=self.b, author=self.parent, reason="Confidentiel")
        row = tests.api(self.teacher, "bookings")[0]
        self.assertEqual(row["settlement"], "disputed")
        self.assertNotIn("Confidentiel", str(row))
        self.assertEqual(
            self.read()["totals"]["disputed"]["amount"], row["price"]["total"]
        )

    def test_exclusive_totals_and_filters(self):
        self.make("Déclaré payé")
        self.make("Réception confirmée")
        self.make(state="Annulée")
        self.make(state="Expirée")
        dispute = self.make("Réception confirmée")
        for _ in range(2):
            Ticket.objects.create(booking=dispute, author=self.parent, reason="Privé")
        for state, payment, amount in [
            ("success", "Confirmé par Jèko", 5000),
            ("pending", "", 5000),
            ("uncertain", "", 5000),
            ("success", "Confirmé par Jèko", 5001),
        ]:
            Checkout.objects.create(
                booking=self.make(payment),
                amount=amount,
                state=state,
                method="wave",
                request_id=uuid4(),
                next_check=self.today,
                redirect="secret",
            )
        data = self.read()
        self.assertEqual(data["count"], 8)
        self.assertEqual(data["overview"]["completed"], 8)
        self.assertEqual(data["overview"]["cancelled"], 1)
        self.assertEqual(data["overview"]["expired"], 1)
        self.assertEqual(data["overview"]["open_tickets"], 2)
        self.assertEqual(data["overview"]["unassigned"], 2)
        for status, total in data["totals"].items():
            n = {"review": 2, "allowance": 0}.get(status, 1)
            self.assertEqual(total, dict(amount=n * 5000, count=n))
        filtered = self.read("?status=review")
        self.assertEqual(filtered["totals"], data["totals"])
        self.assertEqual(filtered["count"], 2)
        self.assertEqual({item["status"] for item in filtered["items"]}, {"review"})
        for text in (
            "secret",
            "Privé",
            self.parent.name,
            self.parent.phone,
            str(self.b.pk),
            self.b.child.nickname,
        ):
            self.assertNotIn(text, str(data))

    def test_roles_scope_and_cases(self):
        for client in (self.teacher, self.p, tests.login(3, "support")):
            tests.api(client, "admin/finance", status=403)
        PrivacyRequest.objects.create(owner=self.parent, kind="export")
        ReviewModeration.objects.create(booking=self.b)
        Ticket.objects.create(booking=self.b, author=self.parent)
        self.assertEqual(self.read()["overview"]["moderation"], 1)
        Account.objects.filter(pk=self.parent.pk).update(fixture=False)
        data = self.read()
        self.assertTrue(data["fixture"])
        self.assertEqual(data["count"], 0)
        for key in ("requests", "privacy", "moderation", "open_tickets"):
            self.assertEqual(data["overview"][key], 0)
        Account.objects.filter(roles__contains=["admin"]).update(fixture=False)
        Account.objects.filter(pk=self.b.tutor_id).update(fixture=False)
        self.read(status=403)
        Session.objects.filter(role="admin").update(sms_verified=True)
        with patch("core.sms.gateway_configured", return_value=True):
            data = self.read()
        self.assertFalse(data["fixture"])
        self.assertEqual(data["overview"]["privacy"], 1)
        self.assertEqual(data["count"], 1)
        self.assertEqual(data["items"][0]["status"], "disputed")

    def test_period_pagination_and_safety_hold(self):
        for _ in range(20):
            self.make()
        self.make(when=self.today - timedelta(days=1))
        audit(self.parent, "finish", self.b)
        Booking.objects.filter(pk=self.b.pk).update(state="En revue")
        day = self.today.date().isoformat()
        query = f"?start={day}&end={day}"
        data = self.read(query)
        second = self.read(query + "&page=2")
        self.assertEqual(
            (data["count"], data["pages"], len(data["items"])), (21, 2, 20)
        )
        self.assertEqual(data["totals"]["disputed"]["count"], 1)
        self.assertEqual(len(second["items"]), 1)
        self.assertEqual(len({i["ref"] for i in data["items"] + second["items"]}), 21)
        self.assertEqual(set(data["items"][0]), {"ref", "date", "amount", "status"})

    def test_invalid_filters(self):
        for query in (
            "start=0001",
            "end=0001-01-01",
            "page=0",
            "status=paid",
            "phone=1",
            "start=2025-01-01&end=2026-01-02",
            "end=2025-01-01&start=2026-01-01",
            "page=1&page=2",
        ):
            self.read("?" + query, 422)
