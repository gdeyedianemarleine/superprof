from datetime import timedelta
from unittest.mock import patch
from uuid import uuid4

from django.test import TransactionTestCase

from . import tests
from .common import now
from .lessons import REVIEW, issue
from .models import Account, Booking, Event, Session, StaffRestrictions, Ticket
from .support_monitor import ROOT, agent_code


class SupportMonitorTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.admin = tests.login(7, "admin")
        self.support = tests.login(3, "support")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.b = Booking.objects.get()
        self.ticket = issue(self.b, self.b.quote.parent, "Confidentiel", "absence")
        self.agent = self.ticket.agent
        self.target = Account.objects.create(
            phone="+2250100001011", roles=["support"], name="Privé"
        )
        self.url = f"{ROOT}/{self.ticket.pk}"
        self.data = dict(version=1, agent=str(self.target.pk), reason="load")

    def test_web_admin_and_filters(self):
        for actor in (self.support, self.p, self.teacher):
            tests.api(actor, ROOT, status=403)
            tests.api(actor, self.url + "/agents", status=403)
            tests.api(actor, self.url + "/reassign", self.data, status=403)
        for query in ("queue=other", "queue=active&queue=old", "page=0", "id=1"):
            tests.api(self.admin, ROOT + "?" + query, status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ROOT, status=403)
        self.assertFalse(Event.objects.filter(resource=self.ticket.pk).exists())

    def test_minimal_data_priority_and_wait(self):
        stamp = now()
        Booking.objects.update(state=REVIEW)
        Ticket.objects.update(agent=None, created=stamp - timedelta(hours=24))
        with patch("core.support_monitor.now", return_value=stamp):
            data = tests.api(self.admin, ROOT + "?queue=waiting")
        self.assertEqual(
            data["counts"], dict(active=1, priority=1, waiting=1, old=1, closed=0)
        )
        self.assertTrue(data["items"][0]["priority"])
        self.assertEqual(data["items"][0]["agent"], "")
        for secret in (
            self.b.quote.parent.phone,
            str(self.b.tutor_id),
            "Confidentiel",
            str(self.agent.pk),
            self.target.name,
        ):
            self.assertNotIn(secret, str(data))
        Account.objects.filter(pk=self.b.tutor_id).update(fixture=True)
        self.assertEqual(tests.api(self.admin, ROOT)["counts"]["active"], 0)
        tests.api(self.admin, self.url + "/reassign", self.data, status=404)

    def test_reassignment_audited_and_access_transferred(self):
        path = self.url + "/reassign"
        agents = tests.api(self.admin, self.url + "/agents")
        self.assertNotIn(self.target.phone, str(agents))
        self.assertNotIn(self.target.name, str(agents))
        self.assertIn(
            dict(id=str(self.target.pk), code=agent_code(self.target.pk), workload=0),
            agents["items"],
        )
        self.assertNotIn(str(self.agent.pk), str(agents))
        tests.api(self.admin, path, self.data | {"version": True}, status=422)
        tests.api(self.admin, path, self.data | {"reason": "secret"}, status=422)
        tests.api(self.admin, path, self.data | {"agent": str(uuid4())}, status=404)
        self.assertEqual(tests.api(self.admin, path, self.data), {"version": 2})
        tests.api(self.admin, path, self.data, status=409)
        self.assertEqual(tests.api(self.support, "admin/tickets"), [])
        self.assertEqual(
            Event.objects.filter(
                resource=self.ticket.pk, recipient=self.target, actor__roles=["admin"]
            ).count(),
            1,
        )
        self.assertEqual(
            tests.api(self.admin, ROOT)["items"][0]["agent"], agent_code(self.target.pk)
        )

    def test_role_change_conflict_and_closed(self):
        path = self.url + "/reassign"
        for agent in (self.agent, self.b.tutor, self.b.quote.parent):
            tests.api(
                self.admin, path, self.data | {"agent": str(agent.pk)}, status=409
            )
        StaffRestrictions.objects.create(owner=self.target, denied=["tickets"])
        tests.api(self.admin, path, self.data, status=409)
        self.assertNotIn(
            str(self.target.pk), str(tests.api(self.admin, self.url + "/agents"))
        )
        StaffRestrictions.objects.create(owner=self.agent, denied=["tickets"])
        self.assertEqual(tests.api(self.admin, ROOT)["counts"]["waiting"], 1)
        Ticket.objects.update(state="Clôturé")
        tests.api(self.admin, path, self.data, status=409)
        tests.api(self.admin, self.url + "/agents", status=409)
        self.assertEqual(
            tests.api(self.admin, ROOT + "?queue=closed")["counts"]["closed"], 1
        )
