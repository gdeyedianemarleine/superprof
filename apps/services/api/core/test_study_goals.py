from django.test import TransactionTestCase

from . import tests, test_learner_progress
from .family_budget import period
from .models import Booking, Block, Event, Session
from .study_goals import ROOT, months
from .study_models import StudyGoal


class StudyTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    duplicate = test_learner_progress.LearnerProgressTests.duplicate

    def setUp(self):
        test_learner_progress.LearnerProgressTests.setUp(self)
        Session.objects.filter(owner_id=self.b.quote.parent_id).update(
            sms_verified=True
        )
        self.route = f"{ROOT}/{self.b.pk}"
        self.month = months()[0]
        self.share = dict(
            action="share", allowExport=False, month=self.month, version=0
        )
        self.update = dict(
            action="update",
            month=self.month,
            version=1,
            objective="Mieux convertir",
            skill="=1+1",
            chapter="Mesures",
            level="En cours",
            exam="BEPC",
        )

    def test_grant_revocation_and_private_export(self):
        self.assertEqual(tests.api(self.teacher, ROOT)["items"], [])
        tests.api(self.teacher, self.route, self.update, 403)
        tests.api(self.p, self.route, self.share)
        tests.api(self.p, self.route, self.update, 403)
        tests.api(self.teacher, self.route, self.update)
        self.assertNotIn("Mieux convertir", StudyGoal.objects.get().payload)
        self.assertEqual(
            tests.api(self.teacher, ROOT)["items"][0]["fields"]["exam"], "BEPC"
        )
        export = dict(action="export", version=2, month=self.month)
        tests.api(self.teacher, self.route, export, 403)
        data = tests.api(self.p, self.route, export)["csv"]
        self.assertIn("'=1+1", data)
        self.assertNotIn(self.b.child.nickname, data)
        self.assertNotIn(str(self.b.child_id), data)
        tests.api(self.p, self.route, export | dict(action="revoke"))
        self.assertEqual(tests.api(self.teacher, ROOT)["items"], [])
        tests.api(self.teacher, self.route, export | dict(version=3), 403)

    def test_requests_do_not_book_or_charge(self):
        tests.api(self.p, self.route, self.share | dict(allowExport=True))
        tests.api(self.teacher, self.route, self.update)
        data = dict(action="ask", version=2, month=self.month)
        self.assertIn(
            "BEPC",
            tests.api(self.teacher, self.route, data | dict(action="export"))["csv"],
        )
        tests.api(self.p, self.route, data)
        tests.api(self.p, self.route, data, 409)
        tests.api(self.p, self.route, data | dict(version=3, action="accept"), 403)
        tests.api(self.teacher, self.route, data | dict(version=3, action="accept"))
        self.assertEqual(tests.api(self.p, ROOT)["items"][0]["extra"], "accepted")
        self.assertEqual(Booking.objects.count(), 1)
        self.assertEqual(self.b.payment, "")

    def test_scope_and_rejection(self):
        self.duplicate()
        self.assertEqual(len(tests.api(self.p, ROOT)["items"]), 1)
        tests.api(self.p, ROOT + "?month=1900-01", status=422)
        tests.api(self.p, self.route, self.share | dict(allowExport=1), 422)
        tests.api(self.p, self.route, self.share)
        self.assertFalse(
            tests.api(self.teacher, ROOT + "?month=" + months()[1])["items"]
        )
        for invalid in (
            dict(skill="contact@abc.net"),
            dict(exam="inconnu"),
            dict(chapter=""),
        ):
            tests.api(self.teacher, self.route, self.update | invalid, 422)
        Block.objects.create(owner=self.b.tutor, target=self.b.quote.parent)
        self.assertFalse(tests.api(self.teacher, ROOT)["items"])
        tests.api(self.teacher, self.route, self.update, 404)
        tests.api(
            self.p, self.route, dict(action="revoke", month=self.month, version=1)
        )

        self.assertIsNone(
            Event.objects.get(
                resource=StudyGoal.objects.get().pk,
                action="Partage des objectifs retiré",
            ).recipient_id
        )

    def test_history_is_read_only_and_private(self):
        tests.api(self.p, self.route, self.share | dict(allowExport=True))
        tests.api(self.teacher, self.route, self.update)
        previous = months()[2]
        StudyGoal.objects.update(month=period(previous)[0].date())
        history = tests.api(self.p, ROOT + "?month=" + previous)
        self.assertFalse(history["editable"])
        self.assertTrue(history["items"][0]["canExport"])
        self.assertFalse(tests.api(self.teacher, ROOT)["items"])
        tests.api(self.teacher, ROOT + "?month=" + previous, status=422)
        command = dict(month=previous, version=2, action="ask")
        tests.api(self.p, self.route, command, 409)
        tests.api(self.teacher, self.route, command | dict(action="export"), 422)
        tests.api(self.p, self.route, command | dict(action="revoke"))
        self.assertFalse(StudyGoal.objects.get().shared)
