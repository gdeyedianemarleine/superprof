from uuid import uuid4

from django.core.management import call_command
from django.test import TestCase, override_settings

from .common import Failure, open_box
from .models import Account, Event, Session, StaffRestrictions
from .tests import api, login
from .ticket_assignment import staff
from .permissions import enforce


@override_settings(
    CACHES={"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
)
class PermissionTests(TestCase):
    def setUp(self):
        call_command("demo")
        self.admin = login(7, "admin")
        self.support = login(3, "support")
        self.agent = Account.objects.get(roles=["support"])
        self.path = f"admin/accounts/{self.agent.pk}/permissions"
        self.reason = "Répartition des missions de permanence"

    def test_scope_and_invalid_updates(self):
        api(self.support, self.path, status=403)
        api(login(0, "parent"), self.path, status=403)
        for role in ("admin", "parent"):
            pk = Account.objects.filter(roles=[role]).first().pk
            api(self.admin, f"admin/accounts/{pk}/permissions", status=404)
        self.assertEqual(
            self.admin.get(
                "/api/v1/" + self.path, HTTP_X_MINPROF="1", HTTP_X_MOBILE="1"
            ).status_code,
            403,
        )
        record = api(self.admin, self.path)
        for fields in [
            dict(denied=["documents"]),
            dict(denied=["tickets", "tickets"]),
            dict(denied=["admin"]),
            dict(reason="x"),
            dict(roles=["admin"]),
            dict(version=True),
        ]:
            api(
                self.admin,
                self.path,
                dict(version=record["version"], reason=self.reason, denied=["tickets"])
                | fields,
                422,
            )
        self.assertFalse(StaffRestrictions.objects.exists())
        self.assertEqual(api(self.admin, self.path), record)

    def test_scoped_denial_and_restore(self):
        before = api(self.admin, self.path)
        self.assertEqual(before["denied"], [])
        req = dict(
            version=before["version"],
            reason=self.reason,
            denied=["tickets", "privacy", "messages", "reviews"],
        )
        change = api(self.admin, self.path, req)
        self.assertEqual(change["version"], before["version"] + 1)
        self.assertFalse(Session.objects.filter(owner=self.agent).exists())
        api(self.support, "admin/tickets", status=401)
        api(self.admin, self.path, req, 409)
        event = Event.objects.get(
            resource=self.agent.pk, action="Permissions modifiées"
        )
        proof = Event.objects.get(
            resource=event.pk, action__startswith="Motif permissions "
        )
        self.assertNotIn(self.reason, proof.action)
        self.assertEqual(
            open_box(proof.action.removeprefix("Motif permissions "))["reason"],
            self.reason,
        )
        history = api(self.admin, self.path.replace("permissions", "history"))
        self.assertEqual(history[0]["operation"], "Permissions modifiées")
        self.assertNotIn(self.reason, str(history))
        client = login(3, "support")
        api(client, "admin/tickets")
        for key in req["denied"]:
            self.assertFalse(staff(True, key).filter(pk=self.agent.pk).exists())
            api(client, f"admin/{key}/{uuid4()}", {}, 403)
        restored = api(
            self.admin, self.path, dict(req, version=change["version"], denied=[])
        )
        self.assertEqual(restored["denied"], [])
        self.assertTrue(staff(True).filter(pk=self.agent.pk).exists())
        api(login(3, "support"), f"admin/tickets/{uuid4()}", {}, 404)

    def test_assignment_filters_by_capability(self):
        from .models import PrivacyRequest
        from .privacy import assign_pending

        owner = Account.objects.filter(roles=["parent"]).first()
        case = PrivacyRequest.objects.create(
            owner=owner, agent=self.agent, kind="export"
        )
        other = Account.objects.create(
            phone="+2250100000098", roles=["support"], fixture=True
        )
        api(
            self.admin,
            self.path,
            dict(version=self.agent.version, denied=["privacy"], reason=self.reason),
        )
        self.assertTrue(staff(True, "tickets").filter(pk=self.agent.pk).exists())
        self.assertEqual(assign_pending(), 1)
        case.refresh_from_db()
        self.assertEqual(case.agent_id, other.pk)
        self.assertEqual(assign_pending(), 0)

    def test_verifier_restrictions(self):
        agent = Account.objects.get(roles=["verifier"])
        path = f"admin/accounts/{agent.pk}/permissions"
        api(
            self.admin,
            path,
            dict(
                version=agent.version,
                denied=["documents", "applications"],
                reason=self.reason,
            ),
        )
        client = login(2, "verifier")
        api(client, "admin/applications")
        api(client, f"documents/{uuid4()}", status=403)
        api(client, f"admin/applications/{uuid4()}/decision", {}, 403)
        session = Session.objects.filter(owner=agent).first()
        with self.assertRaises(Failure):
            enforce(session, "documents/<uuid:id>", "HEAD")
