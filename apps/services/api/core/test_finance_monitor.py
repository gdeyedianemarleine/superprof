"""Contrôles d'accès et rapprochement financier du tableau de bord."""

from datetime import timedelta
from unittest.mock import patch

from django.test import TransactionTestCase

from . import tests, test_plan_refunds, test_settlements
from .common import now
from .finance_monitor import ROOT, renewal_status
from .models import Account, Event, Session, Ticket
from .renewal_models import RenewalPolicy

EMPTY = dict(count=0, amount=0)


class LessonMonitor(TransactionTestCase):
    reserve = tests.Pilot.reserve
    post = test_settlements.SettlementFlows.post

    def setUp(self):
        test_settlements.SettlementFlows.setUp(self)

    def test_access(self):
        tests.api(self.admin, ROOT, status=403)
        tests.api(self.p, ROOT, status=403)
        tests.api(self.teacher, ROOT, status=403)
        Account.objects.filter(roles=["admin"]).update(fixture=False)
        tests.api(self.admin, ROOT, status=403)
        Session.objects.filter(role="admin").update(sms_verified=True)
        tests.api(self.admin, ROOT + "?owner=1", status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ROOT, status=403)

    def test_payout_and_refund(self):
        test_settlements.SettlementFlows.enable_admin(self)
        self.post()
        report = tests.api(self.admin, ROOT)
        self.assertEqual(report["payouts"], dict(count=1, amount=3000))
        self.assertEqual((report["commission"], report["paid"]), (500, 1500))
        self.assertNotIn(str(self.owner.pk), str(report))
        self.assertNotIn(self.owner.phone, str(report))
        tests.api(self.p, self.path, self.payload | dict(version=2, amount=1000))
        report = tests.api(self.admin, ROOT)
        self.assertEqual(report["lessonPending"], dict(count=1, amount=1000))
        self.assertEqual(report["payouts"], EMPTY)
        Event.objects.filter(action="Confirmé par Jèko").delete()
        report = tests.api(self.admin, ROOT)
        self.assertEqual(report["lessonPending"], EMPTY)
        self.assertEqual((report["commission"], report["paid"]), (0, 0))

    def test_disputed(self):
        test_settlements.SettlementFlows.enable_admin(self)
        Ticket.objects.create(booking=self.b, author=self.owner, reason="Litige")
        self.assertEqual(tests.api(self.admin, ROOT)["payouts"], EMPTY)

    def test_worker(self):
        with patch("core.finance_monitor.cache") as cache:
            cache.get.return_value = None
            self.assertEqual(renewal_status(), ("missing", 0))
            cache.get.return_value = {"failed": 0}
            self.assertEqual(renewal_status(), ("ok", 0))
            cache.get.return_value = {"failed": 3}
            self.assertEqual(renewal_status(), ("failed", 3))
            cache.get.side_effect = ConnectionError()
            self.assertEqual(renewal_status(), ("cache", 0))


class PlanMonitor(TransactionTestCase):
    reserve = tests.Pilot.reserve
    setUp = test_plan_refunds.PlanRefundTests.setUp

    def test_plan_and_renewal(self):
        test_plan_refunds.PlanRefundTests.request(self)
        report = tests.api(self.admin, ROOT)
        self.assertEqual(report["activePaid"], 1)
        self.assertEqual(report["planPending"], dict(count=1, amount=1000))
        tests.api(self.admin, self.action, self.decision)
        report = tests.api(self.admin, ROOT)
        self.assertEqual(report["planPending"], EMPTY)
        self.assertEqual(report["planApproved"], dict(count=1, amount=1000))
        RenewalPolicy.objects.update_or_create(
            owner=self.owner, defaults=dict(enrollment=self.item, enabled=True)
        )
        self.item.expires = now() - timedelta(minutes=1)
        self.item.save()
        report = tests.api(self.admin, ROOT)
        self.assertEqual(report["activePaid"], 0)
        self.assertEqual(report["due"], 1)
        Account.objects.filter(pk=self.owner.pk).update(fixture=True)
        report = tests.api(self.admin, ROOT)
        self.assertEqual(report["due"], 0)
        self.assertEqual(report["planApproved"], EMPTY)
