"""Vérifications croisées des parcours après confirmation et report."""

from datetime import timedelta
from django.test import TransactionTestCase
from . import test_reschedule as move
from .models import Booking
from .tests import api
from .common import date


class CombinedFlows(TransactionTestCase):
    reserve = move.Reschedule.reserve
    confirm = move.Reschedule.confirm
    setUp = move.Reschedule.setUp

    def test_move_changes_preview_without_copying_agreement(self):
        weekly = self.booking + "/weekly"
        previous = api(self.p, weekly)
        old = dict(
            version=previous["version"],
            starts=[previous["items"][0]["start"]],
            total=5000,
        )
        api(self.teacher, self.path, self.proposal)
        self.assertEqual(api(self.p, weekly)["items"], previous["items"])
        api(self.p, self.path, self.accept)
        api(self.p, weekly, old, 409)
        updated = api(self.p, weekly)
        start = updated["items"][0]["start"]
        self.assertEqual(date(start), self.target + timedelta(weeks=1))
        result = api(
            self.p, weekly, dict(version=updated["version"], starts=[start], total=5000)
        )
        new = "bookings/" + result["items"][0]["id"]
        api(self.p, new + "/contact", status=403)
        api(self.p, new + "/assessment", status=409)
        api(self.p, new + "/weekly", status=409)
        self.assertEqual(Booking.objects.get(state="En attente").reschedule, {})
        self.assertEqual(Booking.objects.count(), 2)

    def test_cancel_invalidates_pending_move_and_access(self):
        api(self.p, self.path, self.proposal)
        api(
            self.p,
            self.booking + "/actions",
            dict(action="cancel", version=3, reason="Indisponible"),
        )
        self.b.refresh_from_db()
        self.assertFalse(self.b.reschedule)
        self.assertFalse(self.b.reminder_set.exists())
        api(self.teacher, self.path, self.accept, 409)
        api(self.p, self.booking + "/contact", status=403)
        api(self.p, self.booking + "/weekly", status=409)
        api(self.teacher, self.booking + "/assessment", status=409)
