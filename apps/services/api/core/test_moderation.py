from django.test import TransactionTestCase

from . import tests
from .common import now
from .models import Account, Booking, Event, ReviewModeration


class ReviewTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    search = tests.Pilot.search

    def setUp(self):
        tests.Pilot.setUp(self)
        self.support = tests.login(3, "support")
        self.booking_path = self.reserve()
        self.booking = Booking.objects.get()
        Booking.objects.update(state="Terminée", closed=now())
        self.report_path = f"reviews/{self.booking.pk}/report"

    def rate(self, rating=4, status=200, version=1):
        tests.api(
            self.p,
            self.booking_path + "/actions",
            dict(
                action="review", version=version, rating=rating, text="Cours de qualité"
            ),
            status,
        )

    def report(self):
        self.rate()
        case = tests.api(
            self.teacher, self.report_path, dict(reason="Motif privé", version=2)
        )
        self.assertEqual(case["state"], "Signalé")
        self.appeal_path = "reviews/" + case["id"] + "/appeal"
        self.admin_path = "admin/reviews/" + case["id"]

    def decide(self, hide, version=1, status=200):
        return tests.api(
            self.support,
            self.admin_path,
            dict(hide=hide, version=version, decision=f"Justification {version}"),
            status,
        )

    def count(self, expected):
        profile = self.search()["items"][0]
        self.assertEqual(profile["name"], "Awa K.")
        self.assertEqual(profile["count"], expected)
        self.assertEqual(len(profile["reviews"]), expected)

    def test_unique_score_and_nonpublic_review(self):
        for invalid in [True, 1.0, 0, 6]:
            self.rate(invalid, 422)
        self.rate()
        self.rate(version=2, status=409)
        self.count(1)
        Booking.objects.update(state="En revue")
        self.count(0)

    def test_report_private_restore_and_conflicts(self):
        self.report()
        self.count(0)
        tests.api(self.teacher, self.report_path, dict(reason="Encore", version=2), 409)
        self.decide("true", status=422)
        tests.api(
            self.support, self.admin_path, dict(version=1, hide=True, decision=" "), 422
        )
        self.assertEqual(self.decide(True)["state"], "Masqué")
        self.decide(False, status=409)
        teacher = tests.api(self.teacher, "bookings")[0]
        self.assertEqual(teacher["review"], "")
        self.assertEqual(teacher["moderation"]["decision"], "")
        self.assertNotIn("Motif privé", str(tests.api(self.p, "bookings")))
        appealed = tests.api(
            self.p, self.appeal_path, dict(version=2, reason="Précision auteur")
        )
        self.assertEqual(appealed["state"], "Réexamen")
        self.count(0)
        self.assertEqual(self.decide(False, 3)["state"], "Rétabli")
        self.count(1)
        case = ReviewModeration.objects.get()
        self.assertEqual(case.decision, "Justification 1")
        self.assertEqual(case.final_decision, "Justification 3")
        self.assertNotIn("Précision auteur", str(tests.api(self.teacher, "bookings")))
        self.assertNotIn(
            "Justification", str(list(Event.objects.values_list("action", flat=True)))
        )

    def test_confirmation_final_and_private_author(self):
        self.report()
        tests.api(self.teacher, "admin/reviews", status=403)
        tests.api(self.other, self.appeal_path, dict(reason="Texte", version=1), 404)
        tests.api(self.p, self.report_path, dict(reason="Texte", version=2), 403)
        tests.api(
            tests.login(5, "teacher"),
            self.report_path,
            dict(reason="Texte", version=2),
            404,
        )
        self.decide(True)
        tests.api(self.p, self.appeal_path, dict(version=2, reason="Autre élément"))
        self.assertEqual(self.decide(True, 3)["state"], "Masquage confirmé")
        tests.api(self.p, self.appeal_path, dict(version=4, reason="Seconde fois"), 409)
        self.count(0)
        self.assertEqual(
            tests.api(self.p, "bookings")[0]["moderation"]["decision"],
            "Justification 3",
        )

    def test_only_assigned_agent(self):
        self.report()
        case = tests.api(self.support, "admin/reviews")[0]
        self.assertEqual(case["reason"], "Motif privé")
        self.assertEqual(
            set(case),
            {
                "id",
                "state",
                "version",
                "decision",
                "rating",
                "review",
                "reason",
                "appeal",
            },
        )
        agent = Account.objects.create(
            fixture=True, phone="+2250100000899", roles=["support"]
        )
        ReviewModeration.objects.update(agent=agent)
        self.assertEqual(tests.api(self.support, "admin/reviews"), [])
        self.decide(True, status=404)

    def test_quarantine_without_support_and_idempotent_assignment(self):
        from .moderation import assign_pending

        Account.objects.filter(roles=["support"]).update(active=False)
        self.report()
        self.count(0)
        self.assertIsNone(ReviewModeration.objects.get().agent_id)
        self.assertEqual(assign_pending(), 0)
        Account.objects.filter(roles=["support"]).update(active=True)
        self.assertEqual(assign_pending(), 1)
        self.assertEqual(assign_pending(), 0)
        self.assertEqual(Event.objects.filter(action="Avis à examiner").count(), 1)
        self.assertEqual(self.decide(False, version=2)["state"], "Rétabli")
        self.count(1)

    def test_reassignment_on_appeal(self):
        from .moderation import assign_pending

        self.report()
        self.decide(True)
        Account.objects.filter(roles=["support"]).update(active=False)
        tests.api(self.p, self.appeal_path, dict(version=2, reason="À vérifier"))
        next_agent = Account.objects.create(
            fixture=True, phone="+2250100000098", roles=["support"]
        )
        self.assertEqual(assign_pending(), 1)
        self.assertEqual(ReviewModeration.objects.get().agent_id, next_agent.pk)
