"""Contrats de confirmation, confidentialité et signalement."""

from unittest.mock import patch

from django.test import TransactionTestCase

from . import tests
from .common import date, mins, now
from .geo import available
from .lessons import REVIEW, WAIT
from .models import Account, Allocation, Booking, Message, Reminder, Ticket


class BookingGuards(TransactionTestCase):
    setUp = tests.Pilot.setUp
    reserve = tests.Pilot.reserve

    def accept(self, booking, value=True, status=200):
        return tests.api(
            self.teacher,
            booking + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=value),
            status,
        )

    def test_same_instant(self):
        teacher = Account(calendar={"0": [[540, 660]]})
        for iso in ["2027-01-11T10:00:00+01:00", "2027-01-11T09:00:00Z"]:
            start = date(iso)
            self.assertTrue(available(teacher, start, start + mins(90), None))

    def test_deadline_after_wait(self):
        path = self.reserve()
        deadline = Booking.objects.get().deadline
        with patch("core.lessons.now", side_effect=[deadline - mins(1), deadline]):
            self.accept(path, status=410)
        self.assertEqual(Booking.objects.get().state, WAIT)
        self.assertIsNone(Allocation.objects.get().reserved)

    def test_strict_agreement_and_summary(self):
        path = self.reserve()
        parent = tests.api(self.p, "bookings")[0]
        teacher = tests.api(self.teacher, "bookings")[0]
        self.assertNotEqual(teacher["nickname"], parent["nickname"])
        self.assertIsNone(teacher["child"])
        for value in [False, "false", 1]:
            self.accept(path, value, 422)
        self.accept(path)

    def test_report_after_deadline(self):
        path = self.reserve()
        Booking.objects.update(deadline=now() - mins(1))
        tests.api(
            self.p,
            path + "/actions",
            dict(action="block", reason="Incident", version=1),
        )
        self.assertEqual(Booking.objects.get().state, REVIEW)
        self.assertFalse(Allocation.objects.exists())
        self.assertEqual(Ticket.objects.count(), 1)

    def test_block_suspends_related_lessons(self):
        path = self.reserve()
        future = self.reserve(start=(now() + mins(2880)).replace(hour=9).isoformat())
        self.accept(future)
        self.accept(path)
        self.assertTrue(Reminder.objects.exists())
        self.assertTrue(tests.api(self.teacher, path + "/meeting"))
        tests.api(self.teacher, path + "/messages", dict(version=2, text="Bonjour"))
        message = Message.objects.get()
        block = dict(
            action="block",
            reason="Contact indésirable",
            version=3,
            message_id=str(message.pk),
        )
        tests.api(self.p, future + "/actions", block | {"version": 2}, 404)
        for _ in range(2):
            answer = tests.api(self.p, path + "/actions", block, key="rejeu-blocage")
            self.assertEqual(str(Ticket.objects.get().pk), answer["ticket"])
        self.assertEqual(Booking.objects.filter(state=REVIEW).count(), 2)
        self.assertFalse(Reminder.objects.exists())
        self.assertEqual(Message.objects.get().text, "Bonjour")
        Ticket.objects.update(decision="Réponse privée")
        self.assertNotIn("Réponse privée", str(tests.api(self.teacher, "bookings")))
        self.assertIn("Réponse privée", str(tests.api(self.p, "bookings")))
        tests.api(self.teacher, path + "/messages", status=403)
        self.assertTrue(all(b["blocked"] for b in tests.api(self.teacher, "bookings")))
        tests.api(self.teacher, path + "/meeting", status=403)
        tests.api(self.teacher, path + "/messages", dict(version=4, text="suite"), 409)
        tests.api(
            self.teacher, future + "/actions", dict(version=3, action="depart"), 409
        )
