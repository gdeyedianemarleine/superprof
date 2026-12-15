"""Un dossier reste dans son environnement, y compris après une ancienne erreur d’affectation."""

from django.test import TransactionTestCase

from . import message_cases, moderation, privacy, tests
from .models import (
    Account,
    Booking,
    Message,
    MessageModeration,
    PrivacyRequest,
    ReviewModeration,
    Ticket,
)
from .ticket_assignment import assign_tickets, initial_agent


class StaffScope(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.booking = Booking.objects.get()
        self.parent = self.booking.quote.parent
        self.demo = Account.objects.get(roles=["support"])
        self.agent = tests.login(3, "support")
        self.live = Account.objects.create(phone="+2250100000887", roles=["support"])
        self.message = Message.objects.create(
            booking=self.booking, sender=self.parent, text="Privé"
        )

    def cases(self):
        return (
            (
                "tickets",
                assign_tickets,
                Ticket.objects.create(
                    booking=self.booking, author=self.parent, agent=self.demo
                ),
            ),
            (
                "messages",
                message_cases.assign_pending,
                MessageModeration.objects.create(message=self.message, agent=self.demo),
            ),
            (
                "reviews",
                moderation.assign_pending,
                ReviewModeration.objects.create(booking=self.booking, agent=self.demo),
            ),
            (
                "privacy",
                privacy.assign_pending,
                PrivacyRequest.objects.create(
                    owner=self.parent, agent=self.demo, kind="export"
                ),
            ),
        )

    def test_legacy_assignment_never_grants_access(self):
        cases = self.cases()
        Account.objects.filter(pk__in=[self.parent.pk, self.booking.tutor_id]).update(
            fixture=False
        )
        for path, assign, case in cases:
            url = "admin/" + path
            self.assertEqual(tests.api(self.agent, url), [])
            tests.api(self.agent, url + "/" + str(case.pk), {"version": 1}, 404)
            self.assertEqual(assign(), 1)
            self.assertEqual(assign(), 0)
            case.refresh_from_db()
            self.assertEqual(case.agent, self.live)
            self.assertEqual(case.version, 2)

    def test_no_cross_assignment_without_replacement(self):
        self.demo.active = False
        self.demo.save()
        self.assertIsNone(initial_agent(self.booking, self.parent))
        for _, assign, case in self.cases():
            self.assertEqual(assign(), 0)
            self.assertEqual(assign(), 0)
            case.refresh_from_db()
            self.assertIsNone(case.agent)
            self.assertEqual(case.version, 2)
