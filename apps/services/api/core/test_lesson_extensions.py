from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from django.db import connections
from django.test import TransactionTestCase

from . import tests
from .common import mins
from .models import Allocation, Booking, Event, LessonExtension
from .tests import api


class FreeExtensions(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.base = self.reserve()
        self.path = self.base + "/extension"
        self.propose = dict(version=0, action="propose", minutes=15)
        self.accept = dict(version=1, action="accept")
        self.b = Booking.objects.get()
        api(
            self.teacher,
            self.base + "/actions",
            dict(version=1, action="accept", arrivalConfirmed=True),
        )
        api(self.teacher, self.base + "/actions", dict(version=2, action="depart"))
        api(self.teacher, self.base + "/actions", dict(version=3, action="arrive"))
        code = api(self.p, self.base + "/actions", dict(action="pin", version=4))[
            "code"
        ]
        api(
            self.teacher,
            self.base + "/actions",
            dict(version=4, action="start", code=code),
        )
        self.b.refresh_from_db()
        self.before = self.b.allocation

    def test_replay_and_price(self):
        self.assertEqual(
            api(self.p, self.path), dict(state="none", minutes=0, version=0)
        )
        old_price = self.b.quote.price
        prop = api(self.teacher, self.path, self.propose)
        self.assertEqual(prop, api(self.p, self.path))
        self.assertEqual(Allocation.objects.get().lesson, self.before.lesson)
        result = api(self.p, self.path, self.accept, key="accept15")
        self.assertEqual(result, dict(state="accepted", minutes=15, version=2))
        self.assertEqual(result, api(self.p, self.path, self.accept, key="accept15"))
        api(self.p, self.path, self.accept, 409)
        api(self.teacher, self.path, self.propose | {"version": 2}, 409)
        self.b.refresh_from_db()
        self.assertEqual(
            self.b.allocation.lesson.upper, self.before.lesson.upper + mins(15)
        )
        self.assertEqual(
            self.b.allocation.reserved.upper, self.before.reserved.upper + mins(15)
        )
        self.assertEqual(self.b.quote.price, old_price)
        self.assertEqual(self.b.payment, "")
        self.assertTrue(
            Event.objects.filter(
                resource=self.b.pk,
                recipient=self.b.tutor,
                action__contains="acceptée · 15 min",
            ).exists()
        )

    def test_access_and_conflict(self):
        api(self.other, self.path, status=404)
        api(self.p, self.path, self.propose, 403)
        for bad in (True, 0, 25, "10", 30.0):
            api(self.teacher, self.path, self.propose | {"minutes": bad}, 422)
        api(self.teacher, self.path, self.propose)
        api(self.teacher, self.path, self.accept, 403)
        api(self.other, self.path, self.accept, 404)
        with patch("core.extensions.available", return_value=False):
            api(self.p, self.path, self.accept, 409)
        with patch("core.extensions.now", return_value=self.before.lesson.upper):
            api(self.p, self.path, self.accept, 409)
        self.assertEqual(LessonExtension.objects.get().state, "pending")
        self.assertEqual(Allocation.objects.get().lesson, self.before.lesson)
        api(self.p, self.path, dict(action="decline", version=1))
        api(self.teacher, self.path, self.propose | {"version": 2, "minutes": 5})
        api(self.p, self.path, self.accept, 409)
        api(self.teacher, self.path, dict(action="withdraw", version=3))
        self.assertEqual(api(self.p, self.path)["state"], "withdrawn")
        self.assertEqual(Allocation.objects.get().reserved, self.before.reserved)
        Booking.objects.update(state="À valider")
        api(self.teacher, self.path, status=409)

    def test_overlap_refused_at_confirmation(self):
        api(self.teacher, self.path, self.propose)
        quote = self.b.quote
        quote.pk = None
        quote.save()
        start = self.before.reserved.upper + mins(10)
        other = Booking.objects.create(
            quote=quote,
            tutor=self.b.tutor,
            child=self.b.child,
            start=start,
            deadline=start,
        )
        Allocation.objects.create(
            booking=other,
            child=other.child,
            tutor=other.tutor,
            lesson=(start, start + mins(60)),
            reserved=(start - mins(10), start + mins(70)),
        )
        api(self.p, self.path, self.accept, 409)
        self.assertEqual(LessonExtension.objects.get().state, "pending")
        self.assertEqual(
            Allocation.objects.get(booking=self.b).lesson, self.before.lesson
        )

    def test_race(self):
        api(self.teacher, self.path, self.propose)

        def send(client, action):
            try:
                from uuid import uuid4

                return client.post(
                    "/api/v1/" + self.path,
                    data=dict(action=action, version=1),
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                    HTTP_IDEMPOTENCY_KEY=str(uuid4()),
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(2) as pool:
            outcomes = list(
                pool.map(send, [self.p, self.teacher], ["accept", "withdraw"])
            )
        self.assertCountEqual(outcomes, [200, 409])
        row = LessonExtension.objects.get()
        self.assertIn(row.state, ("withdrawn", "accepted"))
        self.assertEqual(
            Allocation.objects.get().lesson.upper,
            self.before.lesson.upper + mins(15 if row.state == "accepted" else 0),
        )
