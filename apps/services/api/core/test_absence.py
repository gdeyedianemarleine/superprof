from unittest.mock import patch

from django.test import TransactionTestCase

from . import tests
from .common import now, mins
from .models import Booking, Ticket, Event, Allocation
from .tests import api


class Absence(TransactionTestCase):
    setUp = tests.Pilot.setUp
    reserve = tests.Pilot.reserve

    def confirm(self):
        self.path = self.reserve() + "/actions"
        api(
            self.teacher,
            self.path,
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        self.booking = Booking.objects.get()

    def action(self, client, action, version, reason="Personnel", status=200):
        return api(
            client,
            self.path,
            dict(action=action, version=version, reason=reason),
            status,
        )

    def test_grace_period_private_reply_and_payment(self):
        self.confirm()
        start = self.booking.start
        with patch("core.lessons.now", return_value=start + mins(14)):
            self.action(self.p, "absence", 2, status=409)
        with patch("core.lessons.now", return_value=start + mins(15)):
            self.action(self.p, "absence", 2)
            self.action(self.teacher, "absence", 3, status=409)
        self.action(self.p, "absence_reply", 3, status=409)
        self.action(self.other, "absence_reply", 3, status=404)
        self.action(self.teacher, "absence_reply", 3, " ", 422)
        self.action(self.teacher, "absence_reply", 3, "X" * 501, 422)
        view = api(self.teacher, "bookings")[0]["absence"]
        self.assertTrue(view["can_reply"])
        self.assertEqual(view["reason"], "")
        self.action(self.teacher, "absence_reply", 3, "Réponse privée")
        self.action(self.teacher, "absence_reply", 4, status=409)
        parent = api(self.p, "bookings")[0]["absence"]
        self.assertEqual(parent["reply"], "")
        self.assertEqual(parent["reason"], "Personnel")
        self.assertNotIn(
            "Réponse privée", str(list(Event.objects.values_list("action", flat=True)))
        )
        ticket = Ticket.objects.get()
        self.assertEqual(ticket.reply, "Réponse privée")
        self.assertEqual(ticket.version, 2)
        self.assertIsNotNone(ticket.replied_at)
        Booking.objects.update(state="Terminée")
        self.action(self.p, "paid", 4, status=409)
        self.booking.refresh_from_db()
        self.assertEqual(self.booking.payment, "")
        support = tests.login(3, "support")
        api(
            support,
            "admin/tickets/" + str(ticket.pk),
            dict(state="Clôturé", version=1, decision="Étudié"),
            409,
        )
        api(
            support,
            "admin/tickets/" + str(ticket.pk),
            dict(state="Clôturé", version=2, decision="Étudié"),
        )
        self.booking.refresh_from_db()
        self.assertEqual(self.booking.payment, "")
        self.action(self.p, "paid", 4)

    def test_teacher_claim_block(self):
        self.confirm()
        Booking.objects.update(state="Sur place", start=now() - mins(16))
        self.action(self.teacher, "absence", 2)
        self.assertTrue(api(self.p, "bookings")[0]["absence"]["can_reply"])
        self.action(self.p, "block", 3)
        self.action(self.p, "absence_reply", 4, status=409)
        for actor in (self.p, self.teacher):
            self.assertIsNone(api(actor, "bookings")[0]["absence"])

    def test_closed_ticket_refuses_reply(self):
        self.confirm()
        Booking.objects.update(start=now() - mins(16))
        self.action(self.teacher, "absence", 2)
        Ticket.objects.update(state="Clôturé")
        self.action(self.p, "absence_reply", 3, status=409)
        self.assertFalse(api(self.p, "bookings")[0]["absence"]["can_reply"])

    def test_cancellation(self):
        self.confirm()
        self.action(self.teacher, "cancel", 2)
        self.assertFalse(Allocation.objects.exists())
        parent = api(self.p, "bookings")[0]
        self.assertEqual(parent["cancelled_by"], "teacher")
        self.assertEqual(parent["cancel_reason"], "")
        self.assertEqual(parent["payment"], "")
        self.assertEqual(api(self.teacher, "bookings")[0]["cancel_reason"], "Personnel")
