from datetime import timedelta
from unittest.mock import patch

from django.core.management import call_command
from django.test import TestCase

from .management.commands.simulate import tick
from .models import Block, Booking, Child, Event, Reminder
from .pedagogy import LABEL
from .tasks import cleanup
from .tests import api, login


class LearningTest(TestCase):
    def setUp(self):
        call_command("demo")
        tick(True)
        self.p = login(0, "parent")
        self.t = login(1, "teacher")
        self.other = login(4, "parent")
        self.child = api(self.p, "household/learners")[0]["id"]
        search = api(
            self.p,
            "searches",
            dict(
                home=api(self.p, "addresses")[0]["id"],
                subject="Physique-chimie",
                grade="3e",
                duration=90,
                radius=5000,
                budget=5000,
            ),
        )
        self.base = dict(search=search["id"], offer=search["items"][0]["id"])
        self.details = dict(
            observation="avec_indice",
            exercise="Quel est le poids du livre ?",
            correction="8,5 N",
        )
        self.report = dict(
            acquis="Masse",
            difficultés="Unités",
            devoirs="Révision",
            suite="Exercice",
            durée="90",
        )

    def reserve(self):
        quote = api(self.p, "quotes", self.base)
        api(self.p, "bookings", dict(quote=quote["id"], child=self.child))
        Booking.objects.update(state="En cours")

    def act(self, client, action, status=200, **kw):
        b = Booking.objects.get()
        return api(
            client,
            f"bookings/{b.pk}/actions",
            dict(action=action, version=b.version, **kw),
            status=status,
        )

    def finish(self, reminder=False):
        self.reserve()
        self.act(self.t, "report", **self.report, **self.details)
        self.act(self.p, "finish", reminder=reminder)
        b = Booking.objects.get()
        self.assertEqual(b.followup_at, b.closed + timedelta(days=7))
        return b

    def test_private_objective(self):
        objective = "Convertir une masse"
        foreign = api(self.other, "household/learners")[0]["id"]
        api(self.p, "quotes", self.base | dict(objective=objective, child=foreign), 404)
        api(self.p, "quotes", self.base | dict(objective=objective), 422)
        api(
            self.p,
            "quotes",
            self.base | dict(objective="x" * 161, child=self.child),
            422,
        )
        q = api(
            self.p, "quotes", self.base | dict(objective=objective, child=self.child)
        )
        self.assertEqual(q["objective"], objective)
        child = Child.objects.get(pk=self.child)
        sibling = Child.objects.create(
            owner=child.owner, nickname="Autre", grade=child.grade
        )
        api(self.p, "bookings", dict(quote=q["id"], child=str(sibling.pk)), 409)
        api(
            self.p, "bookings", dict(quote=q["id"], child=self.child, objective="autre")
        )
        self.assertEqual(api(self.p, "bookings")[0]["objective"], objective)
        self.assertNotIn(objective, str(api(self.t, "bookings")))
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.assertEqual(api(self.t, "bookings")[0]["objective"], objective)
        self.assertEqual(api(self.other, "bookings"), [])

    def test_consent_and_exercise_validation(self):
        self.reserve()
        for invalid in [
            dict(observation="sans"),
            dict(exercise=" "),
            dict(correction="x" * 401),
        ]:
            self.act(self.t, "report", 422, **self.report, **(self.details | invalid))
        self.act(self.t, "report", **self.report)
        self.act(self.p, "finish", 422, reminder=True)
        self.act(self.p, "finish")
        self.assertIsNone(Booking.objects.get().followup_at)
        self.assertFalse(Reminder.objects.exists())

    def test_only_parent_once_after_seven_days(self):
        b = self.finish()
        self.assertFalse(Reminder.objects.exists())
        self.act(self.p, "followup", 409, result="seul")
        with patch("core.pedagogy.now", return_value=b.followup_at):
            self.act(self.t, "followup", 409, result="seul")
            self.act(self.other, "followup", 404, result="seul")
            self.act(self.p, "followup", 422, result="inconnu")
            self.act(self.p, "followup", result="seul")
            self.act(self.p, "followup", 409, result="non_observe")
        self.assertEqual(api(self.p, "bookings")[0]["result"], "seul")

    def test_one_generic_notification(self):
        b = self.finish(True)
        with patch("core.tasks.now", return_value=b.followup_at - timedelta(seconds=1)):
            cleanup()
        self.assertFalse(Event.objects.filter(action=LABEL).exists())
        with patch("core.tasks.now", return_value=b.followup_at):
            cleanup()
            cleanup()
        self.assertEqual(Event.objects.get(action=LABEL).recipient, b.quote.parent)
        self.assertNotIn(b.exercise, str(api(login(0, "parent"), "alerts")))

    def test_block_cancels_notification(self):
        b = self.finish(True)
        Block.objects.create(owner=b.tutor, target=b.quote.parent)
        with patch("core.tasks.now", return_value=b.followup_at):
            cleanup()
        self.assertFalse(Event.objects.filter(action=LABEL).exists())
        self.assertFalse(Reminder.objects.exists())
