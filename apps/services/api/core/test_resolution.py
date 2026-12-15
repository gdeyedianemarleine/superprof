from django.test import TransactionTestCase

from . import tests
from .common import audit, mins, now
from .lessons import REVIEW, issue
from .models import Allocation, Block, Booking, Event, Message, Reminder, Ticket
from .resolution import CLOSED_BY_SUPPORT


class ResolutionTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.support = tests.login(3, "support")
        self.path = self.reserve()
        self.accept(self.path)
        self.source = Booking.objects.get()

    def accept(self, path):
        tests.api(
            self.teacher,
            path + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )

    def block(self):
        answer = tests.api(
            self.p,
            self.path + "/actions",
            dict(version=2, action="block", reason="Motif confidentiel"),
        )
        return Ticket.objects.get(pk=answer["ticket"])

    def decide(
        self, ticket, state="Clôturé", decision="Décision privée et motivée", status=200
    ):
        ticket.refresh_from_db()
        return tests.api(
            self.support,
            f"admin/tickets/{ticket.pk}",
            dict(state=state, decision=decision, version=ticket.version),
            status,
        )

    def test_close_related_bookings_only(self):
        second = self.reserve(start=(now() + mins(2880)).replace(hour=10).isoformat())
        self.accept(second)
        ticket = self.block()
        self.assertEqual(Booking.objects.filter(state=REVIEW).count(), 2)
        self.decide(ticket, state="En cours")
        self.decide(ticket, decision="   ", status=422)
        self.assertEqual(Allocation.objects.count(), 2)
        Booking.objects.filter(pk=self.source.pk).update(payment="Déclaré payé")
        Message.objects.create(
            booking=self.source, sender=self.source.tutor, text="Historique"
        )
        Reminder.objects.create(
            booking=self.source, recipient=self.source.tutor, due=now(), label="Rappel"
        )
        self.decide(ticket)
        self.assertFalse(Allocation.objects.exists())
        self.assertFalse(Reminder.objects.exists())
        self.assertTrue(Block.objects.exists())
        self.assertEqual(Message.objects.get().text, "Historique")
        self.source.refresh_from_db()
        self.assertEqual(self.source.payment, "Déclaré payé")
        self.assertEqual(
            Booking.objects.filter(
                state=CLOSED_BY_SUPPORT, meeting="", closed__isnull=False
            ).count(),
            2,
        )
        events = Event.objects.filter(action=CLOSED_BY_SUPPORT)
        self.assertEqual(events.count(), 4)
        self.assertSetEqual(
            set(
                events.filter(resource=self.source.pk).values_list(
                    "recipient_id", flat=True
                )
            ),
            {self.source.tutor_id, self.source.quote.parent_id},
        )
        tests.api(self.teacher, self.path + "/meeting", status=403)
        teacher_view = str(tests.api(self.teacher, "bookings"))
        for hidden in ["Motif confidentiel", "Décision privée", str(ticket.pk)]:
            self.assertNotIn(hidden, teacher_view)

    def test_unrelated_ticket_cannot_close_blocked_booking(self):
        ordinary = issue(self.source, self.source.quote.parent, "Autre litige")
        self.block()
        self.decide(ordinary)
        self.source.refresh_from_db()
        self.assertEqual(self.source.state, REVIEW)
        self.assertTrue(Allocation.objects.exists())
        self.assertFalse(Event.objects.filter(action=CLOSED_BY_SUPPORT).exists())

    def test_suspension_and_unlinked_review_remain_open(self):
        for days in (2, 3):
            self.accept(
                self.reserve(
                    start=(now() + mins(days * 1440)).replace(hour=10).isoformat()
                )
            )
        suspended, separate = Booking.objects.exclude(pk=self.source.pk)
        Booking.objects.exclude(pk=self.source.pk).update(state=REVIEW)
        suspension = issue(suspended, suspended.tutor, "Suspension")
        audit(None, "Suspension", suspension, suspension.agent)
        ticket = self.block()
        audit(ticket.author, f"Séance associée {suspended.pk}", ticket)
        self.decide(ticket)
        self.assertSetEqual(
            set(Booking.objects.filter(state=REVIEW).values_list("pk", flat=True)),
            {suspended.pk, separate.pk},
        )
        self.assertEqual(Allocation.objects.count(), 2)
