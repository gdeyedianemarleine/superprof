from datetime import UTC, datetime, timedelta
from unittest.mock import patch
from django.test import TransactionTestCase
from . import tests, test_payout_history, test_settlements
from .models import Booking, Event, Settlement, Session
from .teacher_goals import ROOT
from .goal_models import TeacherGoal

api = tests.api


class GoalTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    post = test_settlements.SettlementFlows.post

    def setUp(self):
        test_payout_history.PayoutHistoryTests.setUp(self)
        self.stamp = datetime(2031, 6, 20, 12, tzinfo=UTC)
        self.enterContext(patch("core.teacher_goals.now", return_value=self.stamp))
        self.body = dict(month="2031-06", goal=4400, costs=100, version=0)

    def test_private_money_and_version(self):
        self.post(amount=4500)
        Settlement.objects.update(created=self.stamp)
        row = api(self.teacher, ROOT, self.body)
        self.assertEqual(
            (row["paid"], row["commission"], row["result"]), (4500, 500, 4400)
        )
        self.assertNotIn(str(self.b.tutor_id), str(row))
        api(self.teacher, ROOT, self.body, 409)
        change = api(self.teacher, ROOT, self.body | dict(version=1, costs=5000))
        self.assertEqual(change["result"], -500)
        self.assertEqual(TeacherGoal.objects.count(), 1)
        self.assertEqual(api(self.other_teacher, ROOT)["goal"], 0)
        self.assertEqual(api(self.teacher, ROOT + "?month=2031-05")["paid"], 0)
        Event.objects.filter(action="Confirmé par Jèko").delete()
        self.assertEqual(api(self.teacher, ROOT)["paid"], 0)

    def test_only_teacher_and_strict_input(self):
        api(self.p, ROOT, status=403)
        api(self.teacher, ROOT + "?month=2031-13", status=422)
        api(self.teacher, ROOT + "?owner=1", status=422)
        for change in [
            dict(goal=False),
            dict(goal=-1),
            dict(costs=10**9 + 1),
            dict(version=True),
            dict(owner=1),
        ]:
            api(self.teacher, ROOT, self.body | change, 422)
        Session.objects.filter(owner=self.b.tutor).update(sms_verified=False)
        api(self.teacher, ROOT, status=403)
        self.assertFalse(TeacherGoal.objects.exists())

    def test_rates_from_events(self):
        start = self.stamp - timedelta(days=2)
        Booking.objects.update(
            created=start - timedelta(days=1), start=start, deadline=start, closed=start
        )
        before = api(self.teacher, ROOT)
        self.assertEqual(before["response"], dict(total=1, value=0))
        self.assertEqual(before["attendance"]["total"], 0)
        for action, minute in [("accept", -90), ("arrive", 1), ("start", 3)]:
            row = Event.objects.create(
                resource=self.b.pk, actor=self.b.tutor, action=action
            )
            Event.objects.filter(pk=row.pk).update(
                created=start + timedelta(minutes=minute)
            )
        result = api(self.teacher, ROOT)
        self.assertEqual(result["attendance"], dict(total=1, value=1))
        self.assertEqual(result["response"], dict(total=1, value=1))
        self.assertEqual(result["punctuality"], dict(total=1, value=0))
        self.assertEqual(result["retention"], dict(total=0, value=0))
        self.assertNotIn(str(self.owner.pk), str(result))

    def test_retention_counts_distinct_families_not_lessons(self):
        from copy import copy
        from uuid import uuid4

        Booking.objects.update(closed=self.stamp)
        for day in (1, 28):
            previous = self.stamp.replace(month=5, day=day)
            quote = copy(self.b.quote)
            quote.pk = uuid4()
            quote.start = previous
            quote.save(force_insert=True)
            Booking.objects.create(
                tutor=self.b.tutor,
                child=self.b.child,
                quote=quote,
                start=previous,
                deadline=previous,
                state="Terminée",
                closed=previous,
            )
        self.assertEqual(api(self.teacher, ROOT)["retention"], dict(value=1, total=1))
        Booking.objects.filter(pk=self.b.pk).update(state="Annulée")
        self.assertEqual(api(self.teacher, ROOT)["retention"], dict(value=0, total=1))
