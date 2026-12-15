from unittest.mock import patch
from django.core.management import call_command
from django.test import TransactionTestCase
from .common import audit
from .models import Account, Session, Event, Document
from .permission_models import StaffRestrictions
from .verification_monitor import ADMIN, MINE, CAUSES
from .tests import login, api


class MonitorTests(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.teacher = login(1, "teacher")
        self.admin = login(7, "admin")
        self.other = login(5, "teacher")
        self.old = login(2, "verifier")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.owner = Account.objects.get(phone="+2250700000001")
        self.owner.approved = False
        self.owner.reason = "En vérification"
        self.owner.save()
        audit(self.owner, "Dossier transmis", self.owner)
        self.doc = Document.objects.create(
            owner=self.owner, kind="Identité", data=b"confidentiel"
        )
        self.new = Account.objects.create(phone="+2250100000000", roles=["verifier"])
        self.path = f"{ADMIN}/{self.owner.pk}/assign"
        self.body = dict(
            reviewer=str(self.new.pk), version=self.owner.version, cause=CAUSES[1]
        )

    def test_private_queue_and_owner(self):
        board = api(self.admin, ADMIN)
        self.assertEqual(board["total"], 1)
        self.assertEqual(len(board["staff"]), 2)
        self.assertEqual(board["staff"][0]["load"], 0)
        self.assertTrue(board["items"][0]["identity"])
        self.assertFalse(board["items"][0]["diploma"])
        mine = api(self.teacher, MINE)
        self.assertEqual(mine["state"], "pending")
        self.assertEqual(mine["documents"][0]["kind"], "Identité")
        self.assertNotIn(str(self.owner.reviewer_id), str(mine))
        self.assertNotIn(self.owner.phone, str(board))
        self.assertNotIn(self.owner.name, str(board))
        self.assertNotIn(str(self.doc.pk), str(board) + str(mine))
        self.assertNotIn("confidentiel", str(board) + str(mine))
        self.assertEqual(api(self.other, MINE)["documents"], [])
        api(self.admin, MINE, status=403)
        api(self.teacher, ADMIN, status=403)
        api(self.admin, "documents/" + str(self.doc.pk), status=403)
        api(self.admin, "admin/applications", status=403)

    def test_assignment_and_stale_version(self):
        api(self.admin, self.path, self.body)
        self.owner.refresh_from_db()
        self.assertEqual(self.owner.reviewer, self.new)
        self.assertFalse(self.owner.approved)
        self.assertTrue(
            Event.objects.filter(
                actor__roles=["admin"],
                recipient=self.new,
                resource=self.owner.pk,
                action__startswith="Affectation de dossier",
            ).exists()
        )
        api(self.old, "documents/" + str(self.doc.pk), status=404)
        api(self.admin, self.path, self.body, 409)
        self.owner.approved = True
        self.owner.save()
        api(self.admin, self.path, self.body, 404)
        self.assertEqual(api(self.teacher, MINE)["state"], "approved")

    def test_disabled_rights_and_scope(self):
        StaffRestrictions.objects.create(owner=self.new, denied=["documents"])
        StaffRestrictions.objects.create(
            owner=self.owner.reviewer, denied=["applications"]
        )
        queue = api(self.admin, ADMIN + "?unassigned=1")
        self.assertEqual(queue["total"], 1)
        self.assertEqual(queue["staff"], [])
        self.assertIsNone(queue["items"][0]["reviewer"])
        api(self.admin, self.path, self.body, 409)
        api(self.admin, self.path, self.body | dict(approve=True), 422)
        api(self.admin, self.path, self.body | dict(reviewer=str(self.owner.pk)), 404)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        api(self.admin, ADMIN, status=403)
        api(self.admin, self.path, self.body, 403)
        self.assertFalse(api(self.teacher, MINE)["assigned"])

    def test_rejection_reason_is_personal(self):
        self.owner.reason = "Diplôme à renvoyer."
        self.owner.save()
        self.assertEqual(api(self.admin, ADMIN)["total"], 0)
        self.assertEqual(api(self.teacher, MINE)["reason"], self.owner.reason)
        self.assertEqual(api(self.other, MINE)["reason"], "")
