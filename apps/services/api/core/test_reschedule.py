"""F48. L’horaire initial reste opposable jusqu’au second accord."""

from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch

from django.db import connections, transaction
from django.test import TransactionTestCase

from . import tests
from .common import date, mins, now
from .models import Account, Allocation, Booking, Offer, Reminder, Presence
from .tests import api


class Reschedule(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.original = (now() + mins(3 * 1440)).replace(
            hour=9, minute=0, second=0, microsecond=0
        )
        self.target = self.original + mins(1440)
        self.booking = self.reserve(start=self.original.isoformat())
        self.confirm(self.booking)
        self.path = self.booking + "/reschedule"
        self.b = Booking.objects.get()
        self.reminders = set(self.b.reminder_set.values_list("id", flat=True))
        self.proposal = dict(action="propose", version=2, start=self.target.isoformat())
        self.accept = dict(action="accept", version=3)

    def confirm(self, path):
        api(
            self.teacher,
            path + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )

    def unchanged(self):
        self.b.refresh_from_db()
        self.assertEqual(self.b.start, self.original)
        self.assertEqual(self.b.allocation.lesson.lower, self.original)
        self.assertEqual(self.b.allocation.reserved.lower, self.original - mins(10))
        self.assertEqual(
            set(self.b.reminder_set.values_list("id", flat=True)), self.reminders
        )

    def test_atomic_move_and_replay(self):
        data = api(self.p, self.path, self.proposal, key="proposal")
        self.assertEqual(data, api(self.p, self.path, self.proposal, key="proposal"))
        self.assertFalse(data["reschedule"]["can_reply"])
        self.assertEqual(date(data["start"]), self.original)
        self.assertTrue(api(self.teacher, "bookings")[0]["reschedule"]["can_reply"])
        self.unchanged()
        api(self.p, self.path, self.accept, 409)
        api(self.other, self.path, self.accept, 404)
        api(self.teacher, self.path, self.accept | {"version": 2}, 409)
        api(self.teacher, self.path, self.proposal | {"version": 3}, 409)
        api(self.teacher, self.path, self.accept | {"action": "withdraw"}, 409)
        accepted = api(self.teacher, self.path, self.accept, key="agreed")
        self.assertEqual(
            accepted, api(self.teacher, self.path, self.accept, key="agreed")
        )
        self.assertIsNone(accepted["reschedule"])
        self.assertEqual(date(accepted["start"]), self.target)
        self.b.refresh_from_db()
        self.assertEqual(self.b.version, 4)
        self.assertEqual(self.b.quote.price["total"], 5000)
        self.assertEqual(self.b.allocation.lesson.lower, self.target)
        self.assertEqual(self.b.allocation.lesson.upper, self.target + mins(90))
        self.assertEqual(self.b.allocation.reserved.lower, self.target - mins(10))
        self.assertEqual(self.b.allocation.reserved.upper, self.target + mins(100))
        self.assertFalse(Reminder.objects.filter(pk__in=self.reminders).exists())
        self.assertEqual(
            set(self.b.reminder_set.values_list("recipient_id", "due")),
            {
                (u, self.target - mins(delay))
                for u in [self.b.tutor_id, self.b.quote.parent_id]
                for delay in (1440, 60)
            },
        )
        with patch("core.lessons.now", return_value=self.original - mins(30)):
            api(self.teacher, self.booking + "/meeting", status=403)
        with patch("core.lessons.now", return_value=self.target - mins(30)):
            api(self.teacher, self.booking + "/meeting")

    def test_cross_booking_conflict(self):
        api(self.p, self.path, self.proposal)
        second = self.reserve(self.other, start=self.target.isoformat())
        self.confirm(second)
        api(self.teacher, self.path, self.accept, 409)
        self.unchanged()
        self.assertEqual(Allocation.objects.count(), 2)

    def test_recheck_price_calendar_and_block(self):
        api(self.teacher, self.path, self.proposal)
        api(self.teacher, self.path, self.accept, 409)
        offer = Offer.objects.filter(pk=self.b.quote.offer_id)
        offer.update(hourly=9000)
        api(self.p, self.path, self.accept, 409)
        offer.update(hourly=3000)
        Account.objects.filter(pk=self.b.tutor_id).update(calendar={})
        api(self.p, self.path, self.accept, 409)
        self.unchanged()
        api(
            self.p,
            self.booking + "/actions",
            dict(version=3, action="block", reason="Incident"),
        )
        api(self.p, self.path, self.accept | {"version": 4}, 409)
        self.assertIsNone(api(self.teacher, "bookings")[0]["reschedule"])

    def test_decline_withdraw_and_expiry(self):
        earlier = self.original - mins(1440)
        api(self.teacher, self.path, self.proposal | {"start": earlier.isoformat()})
        with patch("core.reschedule.now", return_value=earlier):
            self.assertIsNone(api(self.teacher, "bookings")[0]["reschedule"])
            api(self.p, self.path, self.accept, 409)
            api(self.p, self.path, self.proposal | {"version": 3})
        api(self.teacher, self.path, dict(action="decline", version=4))
        api(self.teacher, self.path, self.proposal | {"version": 5})
        api(self.teacher, self.path, dict(action="withdraw", version=6))
        self.unchanged()
        self.assertEqual(self.b.reschedule, {})

    def test_immediate_can_move_to_scheduled_without_tracking(self):
        live = self.reserve()
        self.confirm(live)
        Presence.objects.all().delete()
        for bad in (
            self.proposal | {"version": True},
            self.proposal | {"amount": 1},
            self.proposal | {"start": "2035-02-03T12:00:00"},
        ):
            api(self.p, live + "/reschedule", bad, 422)
        api(self.p, live + "/reschedule", self.proposal)
        api(self.teacher, live + "/reschedule", self.accept)
        self.assertEqual(Booking.objects.get(pk=live.split("/")[-1]).start, self.target)

    def test_locked_account_does_not_hold_booking(self):
        api(self.p, self.path, self.proposal)

        def accept():
            try:
                return api(self.teacher, self.path, self.accept, 409)
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=1) as pool:
            with transaction.atomic():
                Account.objects.select_for_update().get(pk=self.b.tutor_id)
                pool.submit(accept).result(timeout=10)
        self.unchanged()
        api(self.teacher, self.path, self.accept)
