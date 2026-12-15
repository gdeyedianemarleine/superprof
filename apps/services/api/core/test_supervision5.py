"""Recette indépendante de l’agenda, des suggestions et des choix de confidentialité."""

from collections import Counter
from datetime import datetime, timedelta
from uuid import uuid4

from django.test import TransactionTestCase
from django.utils.timezone import now

from . import test_supervision as baseline
from .models import Booking, Search


class Supervision5(TransactionTestCase):
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    setUp = baseline.Supervision.setUp
    quote_data = baseline.Supervision.quote_data

    def calendar(self, calendar, version=1, status=200, client=None):
        return self.request(
            client or self.t,
            "me/calendar",
            dict(calendar=calendar, version=version),
            status=status,
            method="PUT",
        )

    def test_two_devices_cannot_overwrite_each_other(self):
        second = self.connect(1, "teacher")
        initial = self.request(second, "me")["calendar_version"]
        self.assertEqual(initial, 1)
        self.calendar({"0": [[600, 660], [660, 720]]}, initial)
        self.calendar({"0": []}, initial, 409, second)
        fresh = self.request(second, "me")
        self.assertEqual(fresh["calendar_version"], initial + 1)
        self.assertEqual(fresh["calendar"], {"0": [[600, 720]]})
        self.calendar({"0": []}, initial + 1, client=second)
        self.assertEqual(self.request(self.t, "me")["calendar_version"], initial + 2)

    def test_invalid_calendar_rejected_as_a_whole(self):
        before = self.request(self.t, "me")
        self.calendar({}, client=self.p, status=403)
        self.calendar({}, version=True, status=422)
        self.request(self.t, "me/calendar", dict(calendar={}), 422, method="PUT")
        for bad in [
            {"7": []},
            {"2027-02-29": []},
            {"3": [[600, 660], [630, 720]]},
            {"3": [[600, 600]]},
            {"3": [[0, 1441]]},
            {"3": [[False, 60]]},
            {"3": [[1.5, 60]]},
        ]:
            self.calendar({"2": [[500, 650]], **bad}, status=422)
        after = self.request(self.t, "me")
        for key in ("calendar", "calendar_version"):
            self.assertEqual(before[key], after[key])

    def test_consent_choices_are_separate_and_account_scoped(self):
        history = self.request(self.t, "consents")
        other = self.request(self.p, "consents")
        choices = [("marketing", True), ("marketing", False), ("gps", False)]
        for purpose, granted in choices:
            self.request(self.t, "consents", dict(purpose=purpose, granted=granted))
            presence = self.request(self.t, "me")["presence"]
            self.assertEqual(presence is None, purpose == "gps")
        self.request(self.t, "me/presence", {}, 403)
        rows = self.request(self.connect(1, "teacher"), "consents")
        self.assertEqual(rows[: len(history)], history)
        added = rows[len(history) :]
        self.assertEqual([(r["purpose"], r["granted"]) for r in added], choices)
        for row in added:
            self.assertTrue(row["version"])
            self.assertIsNotNone(datetime.fromisoformat(row["created"]).tzinfo)
        self.assertEqual(self.request(self.p, "consents"), other)
        self.assertEqual(self.request(self.p, "searches", self.filters)["items"], [])
        self.quote_data(planned=True)

    def test_invalid_consent_does_not_change_history(self):
        before = self.request(self.t, "consents")
        for purpose, granted in [("gps", 1), ("marketing", "false"), ("other", True)]:
            self.request(
                self.t, "consents", dict(purpose=purpose, granted=granted), 422
            )
        self.assertEqual(self.request(self.t, "consents"), before)

    def test_slots_limited_to_search_session_and_lifetime(self):
        data = self.quote_data(planned=True)
        route = f"searches/{data['search']}/slots"
        path = route + "?offer=" + data["offer"]
        self.request(self.t, path, status=403)
        for stranger in [self.other, self.connect(0, "parent")]:
            self.request(stranger, path, status=404)
        self.request(self.p, route, status=422)
        self.request(self.p, route + "?offer=abc", status=422)
        self.request(self.p, route + "?offer=" + str(uuid4()), status=404)
        Search.objects.filter(pk=data["search"]).update(
            expires=now() - timedelta(seconds=1)
        )
        self.request(self.p, path, status=410)

    def test_slots_week_bounded_and_private(self):
        data = self.quote_data(planned=True)
        path = f"searches/{data['search']}/slots?offer={data['offer']}"
        result = self.request(self.p, path)
        self.assertEqual(
            set(result), {"offer", "duration", "total", "slots", "timezone"}
        )
        self.assertEqual(result["timezone"], "Africa/Abidjan")
        self.assertEqual(result["offer"], data["offer"])
        self.assertEqual((result["duration"], result["total"]), (90, 5000))
        slots = [datetime.fromisoformat(x) for x in result["slots"]]
        self.assertTrue(slots)
        self.assertEqual(slots, sorted(set(slots)))
        counts = Counter(x.date() for x in slots)
        self.assertLessEqual(max(counts.values()), 3)
        for slot in slots:
            self.assertEqual(slot.utcoffset(), timedelta())
            self.assertIn((slot.date() - now().date()).days, range(7))
        self.assertFalse(Booking.objects.exists())

    def test_planning_without_gps_respects_exceptions_and_requotes(self):
        self.request(self.t, "consents", dict(purpose="gps", granted=False))
        closed = self.start + timedelta(days=1)
        self.calendar(
            {
                str(self.start.weekday()): [[600, 690]],
                str(closed.weekday()): [[600, 690]],
                closed.date().isoformat(): [],
            }
        )
        data = self.quote_data(planned=True)
        path = f"searches/{data['search']}/slots?offer={data['offer']}"
        result = self.request(self.p, path)
        self.assertEqual(
            [datetime.fromisoformat(x) for x in result["slots"]], [self.start]
        )
        chosen = self.quote_data(planned=True)
        self.assertNotEqual(chosen["search"], data["search"])
        self.assertEqual(chosen["offer"], data["offer"])
        quote = self.request(self.p, "quotes", chosen)
        self.assertEqual(quote["price"]["total"], result["total"])
        self.calendar({}, version=2)
        self.request(
            self.p, "bookings", dict(quote=quote["id"], child=self.child["id"]), 409
        )
        self.assertFalse(Booking.objects.exists())
