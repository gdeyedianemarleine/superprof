from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

from django.db import connections
from django.test import TransactionTestCase

from . import tests
from .common import Failure, now
from .lessons import OK, WAIT, book
from .models import (
    Account,
    Allocation,
    Block,
    Booking,
    Event,
    Home,
    Offer,
    Presence,
    Quote,
)


class WeeklyTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.base = self.reserve()
        tests.api(
            self.teacher,
            self.base + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        self.path = self.base + "/weekly"
        self.source = Booking.objects.get()
        self.times = [self.source.start + timedelta(weeks=i) for i in range(1, 5)]
        self.starts = [t.isoformat() for t in self.times]
        self.payload = dict(
            version=self.source.version,
            starts=[self.starts[0], self.starts[3]],
            total=10000,
        )

    def test_only_chosen_dates_pending_no_presence_no_private_copy(self):
        Presence.objects.all().delete()
        Quote.objects.update(objective="objectif strictement privé")
        result = tests.api(self.p, self.path)
        self.assertEqual(result["price"], self.source.quote.price)
        self.assertEqual(result["version"], self.source.version)
        self.assertEqual(
            result["items"],
            [dict(start=t, available=True, reason="") for t in self.starts],
        )
        self.assertEqual(Booking.objects.count(), 1)
        self.assertNotIn("objectif", str(result))
        key = str(uuid4())
        first = tests.api(self.p, self.path, self.payload, key=key)
        self.assertEqual(first, tests.api(self.p, self.path, self.payload, key=key))
        self.assertEqual(first["total"], 10000)
        self.assertEqual(
            [item["start"] for item in first["items"]], self.payload["starts"]
        )
        children = Booking.objects.exclude(pk=self.source.pk)
        self.assertEqual(children.count(), 2)
        for item in children:
            self.assertEqual(
                (item.state, item.tutor_id, item.child_id),
                (WAIT, self.source.tutor_id, self.source.child_id),
            )
            self.assertEqual(item.quote.objective, "")
            self.assertEqual(item.quote.learner_id, item.child_id)
            self.assertEqual(item.quote.price, self.source.quote.price)
            self.assertEqual(item.quote.filters["start"], item.start.isoformat())
            self.assertIsNone(item.allocation.reserved)
        self.source.refresh_from_db()
        self.assertEqual(self.source.state, OK)
        tests.api(self.p, self.path, self.payload, 409)
        tests.api(
            self.teacher,
            "bookings/" + first["items"][0]["id"] + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )

    def test_admin_counts_created_weekly_dates_only(self):
        admin = tests.login(7, "admin")
        path = (
            f"admin/reservations?start={self.source.start.date()}"
            f"&end={self.times[-1].date()}&flag=weekly"
        )
        tests.api(self.p, self.path)
        self.assertEqual(tests.api(admin, path)["stats"]["weekly"], 0)
        result = tests.api(self.p, self.path, self.payload)
        tests.api(
            self.teacher,
            "bookings/" + result["items"][0]["id"] + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        response = tests.api(admin, path)
        self.assertEqual(response["stats"]["weekly"], 2)
        self.assertEqual(response["stats"]["weeklyConfirmed"], 1)
        self.assertEqual(response["stats"]["total"], 2)
        self.assertNotIn(result["items"][0]["id"], str(response))
        self.assertEqual(
            tests.api(admin, path + "&state=Confirm%C3%A9e")["stats"]["weekly"], 1
        )

    def test_conflicts_are_distinct_and_do_not_block_other_dates(self):
        self.reserve(start=self.starts[0])
        cal = self.source.tutor.calendar
        cal[self.times[2].date().isoformat()] = []
        Account.objects.filter(pk=self.source.tutor_id).update(calendar=cal)
        rows = tests.api(self.p, self.path)["items"]
        self.assertEqual([row["available"] for row in rows], [False, True, False, True])
        self.assertIn("élève", rows[0]["reason"])
        self.assertIn("indisponible", rows[2]["reason"])
        tests.api(self.p, self.path, self.payload, 409)
        self.assertEqual(Booking.objects.count(), 2)
        tests.api(
            self.p, self.path, self.payload | dict(starts=[self.starts[1]], total=5000)
        )
        self.assertEqual(Booking.objects.count(), 3)

    def test_other_family_travel_margins(self):
        # 90 min de cours puis 10 min de trajet par séance adjacente.
        for start, offset in zip(self.times, [109, 110]):
            booking = self.reserve(
                c=self.other, start=(start + timedelta(minutes=offset)).isoformat()
            )
            tests.api(
                self.teacher,
                booking + "/actions",
                dict(action="accept", version=1, arrivalConfirmed=True),
            )
        options = tests.api(self.p, self.path)["items"]
        self.assertFalse(options[0]["available"])
        self.assertEqual(options[0]["reason"], "Ce créneau est indisponible.")
        self.assertTrue(options[1]["available"])

    def test_validation_ownership_and_new_price(self):
        for user, status in [(self.teacher, 403), (self.other, 404)]:
            tests.api(user, self.path, status=status)
            tests.api(user, self.path, self.payload, status)
        for data, status in [
            (dict(version=True), 422),
            (dict(version=1), 409),
            (dict(total=9999), 409),
            (dict(starts=[]), 422),
            (dict(starts=self.starts * 2), 422),
            (dict(starts=[self.starts[0]] * 2), 422),
            (dict(starts=[self.starts[0], "autre"]), 422),
            (dict(child=str(uuid4())), 422),
        ]:
            tests.api(self.p, self.path, self.payload | data, status)
        tests.api(self.p, self.path)
        Offer.objects.filter(pk=self.source.quote.offer_id).update(hourly=4000)
        tests.api(self.p, self.path, self.payload, 409)
        tests.api(self.p, self.path, status=409)
        self.assertEqual(Booking.objects.count(), 1)

    def test_inaccessible_source(self):
        person = self.source.quote.parent
        block = Block.objects.create(owner=self.source.tutor, target=person)
        tests.api(self.p, self.path, status=409)
        block.delete()
        Home.objects.filter(owner=person).update(archived=True)
        tests.api(self.p, self.path, self.payload, 409)
        Home.objects.filter(owner=person).update(archived=False)
        Booking.objects.update(state=WAIT)
        tests.api(self.p, self.path, status=409)
        Booking.objects.update(state=OK, start=now() - timedelta(minutes=1))
        tests.api(self.p, self.path, self.payload, 409)
        self.assertEqual(Booking.objects.count(), 1)

    def test_rollback_on_second_booking(self):
        original = Event.objects.count()

        def submit(parent, data):
            if Booking.objects.count() == 2:
                raise Failure("Conflit tardif", 409)
            return book(parent, data)

        with patch("core.weekly.book", side_effect=submit):
            tests.api(self.p, self.path, self.payload, 409)
        self.assertEqual(Booking.objects.count(), 1)
        self.assertEqual(Quote.objects.count(), 1)
        self.assertEqual(Allocation.objects.count(), 1)
        self.assertEqual(Event.objects.count(), original)

    def test_concurrent_submit(self):
        barrier = Barrier(2, timeout=15)

        def submit(client):
            try:
                barrier.wait()
                return client.post(
                    "/api/v1/" + self.path,
                    self.payload,
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                    HTTP_IDEMPOTENCY_KEY=str(uuid4()),
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(
                sorted(pool.map(submit, [self.p, tests.login(0, "parent")])), [200, 409]
            )
        self.assertEqual(Booking.objects.count(), 3)
