"""Alerte F57 sans réservation ni divulgation de la position d’un professeur."""

from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from django.db import connections
from django.test import TransactionTestCase

from . import tests, waitlist
from .common import now, date, mins
from .management.commands.simulate import tick
from .models import Account, Allocation, Block, Booking, Event, Home, Presence, Search
from .tests import api
from .waitlist_models import WaitEntry


class Waitlist(TransactionTestCase):
    setUp = tests.Pilot.setUp
    search = tests.Pilot.search
    path = "me/waitlist"

    def add(self, status=200, **filters):
        search = self.search(**filters)
        self.assertFalse(search["items"])
        return api(self.p, self.path, {"search": search["id"]}, status)

    def test_no_direct_matching_or_third_party(self):
        data = {"search": self.search()["id"]}
        api(self.p, self.path, data, 409)
        empty = {"search": self.search(budget=100)["id"]}
        api(self.other, self.path, empty, 404)
        api(tests.login(0, "parent"), self.path, empty, 404)
        api(self.teacher, self.path, status=403)
        api(self.teacher, self.path, empty, 403)
        api(self.p, self.path, empty | {"tutor": "x"}, 422)
        Search.objects.update(expires=now())
        api(self.p, self.path, empty, 410)
        self.assertFalse(WaitEntry.objects.exists())

    def test_single_notification_even_with_simultaneous_workers(self):
        Presence.objects.all().delete()
        row = self.add(language="Français")
        self.assertEqual(row, self.add(language="Français"))
        self.assertEqual(row["language"], "Français")
        self.assertIsNone(row["start"])
        self.assertTrue(now() + mins(59) < date(row["expires"]) <= now() + mins(60))
        self.assertEqual(
            set(row),
            {
                "id",
                "subject",
                "grade",
                "language",
                "area",
                "duration",
                "budget",
                "radius",
                "start",
                "expires",
            },
        )
        api(self.p, "auth/logout", {})
        tick(True)
        barrier = Barrier(2, timeout=10)

        def run(_):
            try:
                barrier.wait()
                waitlist.poll()
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(run, range(2)))
        self.assertFalse(WaitEntry.objects.exists())
        alerts = api(tests.login(0, "parent"), "alerts")
        self.assertEqual(
            [a["action"] for a in alerts if a["resource"] == row["id"]],
            [waitlist.NOTICE],
        )
        self.assertEqual(api(self.other, "alerts"), [])
        self.assertFalse(Allocation.objects.exists())
        self.assertFalse(Booking.objects.exists())

    def test_cancel_quota_and_expiry(self):
        rows = [self.add(budget=k) for k in range(1, 6)]
        self.add(status=409, budget=6)
        self.assertEqual(api(self.other, self.path)["items"], [])
        self.assertEqual(len(api(self.p, self.path)["items"]), 5)
        url = self.path + "/" + rows[0]["id"]
        api(self.other, url, status=404, method="delete")
        self.assertTrue(api(self.p, url, method="delete")["removed"])
        self.add(budget=6)
        WaitEntry.objects.update(expires=now())
        self.assertEqual(api(self.p, self.path)["items"], [])
        waitlist.poll()
        self.assertFalse(WaitEntry.objects.exists())
        self.assertFalse(Event.objects.filter(action=waitlist.NOTICE).exists())

    def test_planned_respects_start_calendar_and_blocks(self):
        start = (now() + mins(1440)).replace(hour=10, minute=0, second=0, microsecond=0)
        teacher = Account.objects.get(name="Awa K.")
        calendar = teacher.calendar
        Account.objects.filter(pk=teacher.pk).update(calendar={})
        row = self.add(start=start.isoformat(), budget=5000)
        self.assertEqual(date(row["start"]), start)
        self.assertEqual(date(row["expires"]), start)
        Account.objects.filter(pk=teacher.pk).update(calendar=calendar)
        block = Block.objects.create(
            owner=Home.objects.get(pk=self.filters["home"]).owner, target=teacher
        )
        waitlist.poll()
        self.assertTrue(WaitEntry.objects.exists())
        block.delete()
        WaitEntry.objects.update(next_check=now())
        Presence.objects.all().delete()
        waitlist.poll()
        self.assertFalse(WaitEntry.objects.exists())
        self.assertTrue(Event.objects.filter(action=waitlist.NOTICE).exists())

    def test_home_archived_or_account_suspended(self):
        self.add(budget=4200)
        Home.objects.filter(pk=self.filters["home"]).update(archived=True)
        self.assertFalse(api(self.p, self.path)["items"])
        waitlist.poll()
        self.assertFalse(WaitEntry.objects.exists())
        Home.objects.filter(pk=self.filters["home"]).update(archived=False)
        row = self.add(budget=4200, start=(now() + mins(10 * 1440)).isoformat())
        self.assertTrue(
            now() + mins(7 * 1440 - 1) < date(row["expires"]) <= now() + mins(7 * 1440)
        )
        Account.objects.filter(name="Mariam K.").update(active=False)
        waitlist.poll()
        self.assertFalse(WaitEntry.objects.exists())
        self.assertFalse(Event.objects.filter(action=waitlist.NOTICE).exists())
