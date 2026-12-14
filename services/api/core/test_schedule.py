from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from django.core.management import call_command
from django.db import connections
from django.test import TransactionTestCase
from .models import Event
from .tests import api, login


class ScheduleTests(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.teacher = login(1, "teacher")

    def test_concurrent_calendar_edit(self):
        second = login(1, "teacher")
        barrier = Barrier(2, timeout=15)

        def submit(client, day):
            try:
                version = api(client, "me")["calendar_version"]
                barrier.wait()
                response = client.put(
                    "/api/v1/me/calendar",
                    data=dict(calendar={day: [[480, 720]]}, version=version),
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                )
                return response.status_code, day
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = sorted(pool.map(submit, [self.teacher, second], ["0", "5"]))
        self.assertEqual([code for code, _ in results], [200, 409])
        profile = api(self.teacher, "me")
        self.assertEqual(profile["calendar"], {results[0][1]: [[480, 720]]})
        self.assertEqual(profile["calendar_version"], 2)
        self.assertEqual(Event.objects.filter(action="Agenda mis à jour").count(), 1)

    def test_noop_does_not_change_version_and_limits(self):
        cal = api(self.teacher, "me")["calendar"]
        self.assertEqual(
            api(
                self.teacher,
                "me/calendar",
                {"calendar": cal, "version": 1},
                method="put",
            ),
            {"version": 1},
        )
        invalid = [
            {"0": [[i * 2, i * 2 + 1] for i in range(25)]},
            {"1": [[0, 120, 360]]},
            {"2027-01-03": None},
            {"2": "abc"},
        ]
        for data in invalid:
            api(
                self.teacher,
                "me/calendar",
                dict(calendar=data, version=1),
                422,
                method="put",
            )
        self.assertEqual(api(self.teacher, "me")["calendar"], cal)
