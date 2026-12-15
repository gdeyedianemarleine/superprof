from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from django.db import connections
from django.test import TransactionTestCase
from . import tests, test_supervision
from .models import ApplicationDraft, Allocation, Booking, Reminder, Event


class DraftAndResponseTests(TransactionTestCase):
    setUp = test_supervision.Supervision.setUp
    request = test_supervision.Supervision.request
    connect = test_supervision.Supervision.connect
    quote_data = test_supervision.Supervision.quote_data
    reserve = test_supervision.Supervision.reserve
    act = test_supervision.Supervision.act
    form = dict(name="Awa K.", bio="Texte privé du brouillon", language="Français")
    route = "me/application-draft"

    def test_encrypted_snapshot_and_version_after_submission(self):
        data = dict(self.form, version=0)
        saved = tests.api(self.t, self.route, data, method="put")
        self.assertNotIn(self.form["bio"], ApplicationDraft.objects.get().payload)
        self.assertEqual(tests.api(self.t, self.route, saved, method="put"), saved)
        tests.api(
            self.t,
            "tutors/applications",
            dict(self.form, draft_version=saved["version"]),
        )
        self.assertEqual(ApplicationDraft.objects.get().payload, "")
        second = tests.api(self.t, self.route, data, method="put")
        self.assertGreater(second["version"], saved["version"])
        tests.api(self.t, self.route, saved, 409, method="put")

    def test_concurrent_first_save(self):
        second = tests.login(1, "teacher")
        barrier = Barrier(2, timeout=20)

        def submit(client, value):
            try:
                barrier.wait()
                response = client.put(
                    "/api/v1/" + self.route,
                    data=dict(self.form, version=0, bio=value),
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                )
                return response.status_code, value
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = sorted(pool.map(submit, [self.t, second], ["A", "B"]))
        self.assertEqual([s for s, _ in results], [200, 409])
        self.assertEqual(tests.api(self.t, self.route)["bio"], results[0][1])

    def test_invalid_draft_does_not_replace_saved_version(self):
        saved = tests.api(self.t, self.route, dict(self.form, version=0), method="put")
        for bad in [
            dict(version=True),
            dict(name="a" * 41),
            dict(bio="b" * 501),
            dict(language=[]),
            dict(language="a" * 101),
        ]:
            tests.api(self.t, self.route, saved | bad, 422, method="put")
        self.assertEqual(tests.api(self.t, self.route), saved)

    def test_refusal_releases_slot_and_notifies_parent_once(self):
        self.reserve(planned=True)
        self.act(self.p, "refuse", 409, reason="Indisponible")
        self.act(self.t, "refuse", 409, reason="Inconnu")
        self.assertEqual(
            self.act(self.t, "refuse", reason="Trajet impossible")["state"], "Refusée"
        )
        self.assertFalse(Allocation.objects.exists())
        self.assertFalse(Reminder.objects.exists())
        self.assertEqual(Booking.objects.get().meeting, "")
        self.act(self.t, "accept", 409, arrivalConfirmed=True)
        self.assertEqual(
            Event.objects.filter(
                action="refuse · Trajet impossible",
                recipient=Booking.objects.get().quote.parent,
            ).count(),
            1,
        )
        self.reserve(planned=True)
        self.assertEqual(Booking.objects.count(), 2)
