from django.test import TransactionTestCase

from . import tests
from .lessons import issue
from .models import Account, Booking, Event, Ticket
from .ticket_assignment import assign_tickets


class TicketAssignment(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.b = Booking.objects.get()
        self.parent = self.b.quote.parent
        self.support = Account.objects.filter(roles__contains=["support"]).first()
        Account.objects.filter(roles__contains=["support"]).update(active=False)

    def test_no_participant_even_when_support(self):
        Account.objects.filter(pk__in=[self.parent.pk, self.b.tutor_id]).update(
            roles=["support", "parent", "teacher"]
        )
        ticket = issue(self.b, self.parent, "Motif privé", "absence")
        self.assertIsNone(ticket.agent_id)
        self.assertEqual(assign_tickets(), 0)
        Ticket.objects.update(agent=self.b.tutor)
        self.assertEqual(assign_tickets(), 0)
        ticket.refresh_from_db()
        self.assertIsNone(ticket.agent_id)
        self.assertEqual(ticket.version, 2)
        self.support.active = True
        self.support.save()
        self.assertEqual(assign_tickets(), 1)
        self.assertEqual(assign_tickets(), 0)
        ticket.refresh_from_db()
        self.assertEqual(ticket.version, 3)
        self.assertEqual(ticket.agent, self.support)
        self.assertEqual(ticket.kind, "absence")
        event = Event.objects.get(resource=ticket.pk, recipient=self.support)
        self.assertEqual(event.action, "Dossier à examiner")

    def test_reassign_inactive_and_wrong_role_only(self):
        replacement = Account.objects.create(
            fixture=True, phone="000000000000", roles=["support"]
        )
        for state, agent in (
            ("Décision", self.support),
            (
                "Recours",
                Account.objects.create(phone="000000000001", roles=["teacher"]),
            ),
            ("Clôturé", self.support),
            ("Ouvert", replacement),
        ):
            Ticket.objects.create(
                booking=self.b, author=self.parent, state=state, agent=agent
            )
        self.assertEqual(assign_tickets(), 2)
        self.assertEqual(assign_tickets(), 0)
        self.assertEqual(Ticket.objects.filter(agent=replacement, version=2).count(), 2)
        self.assertEqual(Ticket.objects.get(state="Clôturé").agent, self.support)
        self.assertEqual(Ticket.objects.get(state="Ouvert").version, 1)
