"""F22. Tests sur les recherches privées du pilote et les calendriers réels."""

from collections import Counter
from datetime import timedelta
from uuid import uuid4

from django.test import TransactionTestCase

from . import tests
from .common import date, mins, now
from .models import Account, Allocation, Booking, Presence, Search


class SlotTests(TransactionTestCase):
    search = tests.Pilot.search
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.tutor = Account.objects.get(name="Awa K.")
        self.target = (now() + timedelta(days=2)).replace(
            hour=9, minute=0, second=0, microsecond=0
        )
        self.snapshot = self.search()
        self.offer = self.snapshot["items"][0]["id"]
        self.base = f"searches/{self.snapshot['id']}/slots"
        self.url = f"{self.base}?offer={self.offer}"

    def test_scoped_to_session_and_visible_offer(self):
        for client in [self.other, tests.login(0, "parent")]:
            tests.api(client, self.url, status=404)
        tests.api(self.teacher, self.url, status=403)
        for suffix in [
            "",
            "?offer=no",
            "?offer=" + self.offer + "&offer=" + self.offer,
        ]:
            tests.api(self.p, self.base + suffix, status=422)
        tests.api(self.p, self.base + "?offer=" + str(uuid4()), status=404)
        over_budget = self.search(budget=4900)
        tests.api(
            self.p, f"searches/{over_budget['id']}/slots?offer={self.offer}", status=404
        )
        Presence.objects.filter(tutor=self.tutor).delete()
        tests.api(self.p, self.url, status=404)
        Search.objects.filter(pk=self.snapshot["id"]).update(expires=now() - mins(1))
        tests.api(self.p, self.url, status=410)

    def test_plan_without_gps_reuses_offer_and_price(self):
        Presence.objects.all().delete()
        search = self.search(start=self.target.isoformat())
        path = f"searches/{search['id']}/slots?offer={self.offer}"
        response = tests.api(self.p, path)
        self.assertEqual(
            set(response), {"offer", "duration", "timezone", "total", "slots"}
        )
        self.assertEqual(response["timezone"], "Africa/Abidjan")
        self.assertEqual(response["duration"], 90)
        self.assertEqual(response["total"], 5000)
        self.assertEqual(response["offer"], self.offer)
        slots = [date(s) for s in response["slots"]]
        self.assertTrue(slots)
        self.assertEqual(slots, sorted(set(slots)))
        self.assertTrue(
            all(now() < s and 0 <= (s.date() - now().date()).days < 7 for s in slots)
        )
        self.assertLessEqual(max(Counter(s.date() for s in slots).values()), 3)
        self.assertEqual(Search.objects.get(pk=search["id"]).version, search["version"])
        self.assertFalse(Booking.objects.exists())
        selected = self.search(start=slots[-1].isoformat())
        quote = tests.api(
            self.p, "quotes", {"offer": self.offer, "search": selected["id"]}
        )
        self.assertEqual(date(quote["start"]), slots[-1])
        self.assertEqual(quote["price"]["total"], response["total"])

    def test_calendar_exceptions_margins_and_late_conflict(self):
        self.tutor.calendar[self.target.date().isoformat()] = [[540, 750]]
        closed = self.target.date() + timedelta(days=1)
        self.tutor.calendar[closed.isoformat()] = []
        self.tutor.save(update_fields=["calendar"])
        initial = [date(s) for s in tests.api(self.p, self.url)["slots"]]
        self.assertIn(self.target, initial)
        self.assertNotIn(closed, [s.date() for s in initial])
        selection = self.search(start=self.target.isoformat())
        quote = tests.api(
            self.p, "quotes", dict(search=selection["id"], offer=self.offer)
        )
        path = self.reserve(self.other, start=self.target.isoformat())
        tests.api(
            self.teacher,
            path + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        self.assertEqual(Allocation.objects.count(), 1)
        updated = [date(s) for s in tests.api(self.p, self.url)["slots"]]
        self.assertNotIn(self.target, updated)
        # Fin 10 h 30, deux marges de 10 min, pas de 15 min.
        self.assertIn(self.target + mins(120), updated)
        child = tests.api(self.p, "household/learners")[0]["id"]
        tests.api(self.p, "bookings", dict(quote=quote["id"], child=child), 409)
