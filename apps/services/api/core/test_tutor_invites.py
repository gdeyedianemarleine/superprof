from datetime import timedelta
from unittest.mock import patch
from django.core.management import call_command
from django.test import TransactionTestCase

from .common import now, open_box, seal
from .models import Account, ApplicationDraft, Session
from .tests import api, login
from .tutor_invites import ADMIN, MINE, TutorInvite


class TutorInviteTests(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.admin = login(7, "admin")
        self.parent = login(0, "parent")
        self.other = login(4, "parent")
        self.teacher = login(1, "teacher")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.owner = Account.objects.get(phone="+2250700000000")
        self.tutor = Account.objects.get(phone="+2250700000001")
        self.request = dict(
            kind="join", reference=self.owner.pk.hex[:10], language="Français"
        )
        self.ok = dict(version=1, accept=True)

    def test_explicit_acceptance_only(self):
        created = api(self.admin, ADMIN, self.request)
        self.owner.refresh_from_db()
        self.assertEqual(self.owner.roles, ["parent"])
        api(self.admin, ADMIN, self.request, status=409)
        self.assertEqual(api(self.other, MINE)["items"], [])
        result = api(self.parent, MINE)
        self.assertNotIn(self.owner.phone, str(result))
        path = f"{MINE}/{created['id']}/reply"
        api(self.other, path, self.ok, status=404)
        api(self.parent, path, dict(version=1, accept=1), status=422)
        api(self.parent, path, self.ok)
        api(self.parent, path, self.ok, status=409)
        self.owner.refresh_from_db()
        self.assertEqual(self.owner.roles, ["parent", "teacher"])
        self.assertFalse(self.owner.approved)
        self.assertEqual(
            open_box(ApplicationDraft.objects.get(owner=self.owner).payload)[
                "language"
            ],
            "Français",
        )

    def test_edit_only_draft_and_conflict(self):
        data = self.request | dict(
            kind="edit", reference=self.tutor.pk.hex[:10], language="Dioula"
        )
        row = api(self.admin, ADMIN, data)
        path = f"{MINE}/{row['id']}/reply"
        existing = ApplicationDraft.objects.create(
            owner=self.tutor, payload=seal(dict(language="Privé"))
        )
        api(self.teacher, path, self.ok, status=409)
        existing.refresh_from_db()
        self.assertEqual(open_box(existing.payload)["language"], "Privé")
        existing.payload = ""
        existing.save()
        api(self.teacher, path, self.ok)
        self.tutor.refresh_from_db()
        self.assertTrue(self.tutor.approved)
        self.assertEqual(self.tutor.language, "Français")
        self.assertEqual(
            api(self.teacher, "me/application-draft")["language"], "Dioula"
        )

    def test_refusal_cancellation_expiry(self):
        created = api(self.admin, ADMIN, self.request)
        api(self.admin, f"{ADMIN}/{created['id']}/cancel", dict(version=1))
        api(self.parent, f"{MINE}/{created['id']}/reply", self.ok, status=409)
        row = api(self.admin, ADMIN, self.request)
        TutorInvite.objects.update(expires=now() - timedelta(minutes=1))
        api(self.parent, f"{MINE}/{row['id']}/reply", self.ok, status=409)
        row = api(self.admin, ADMIN, self.request)
        api(self.parent, f"{MINE}/{row['id']}/reply", dict(version=1, accept=False))
        api(self.admin, ADMIN, self.request, status=409)
        self.assertFalse(ApplicationDraft.objects.exists())

    def test_no_staff_or_unverified_recipient(self):
        api(self.parent, ADMIN, self.request, status=403)
        api(self.admin, ADMIN, self.request | {"kind": "admin"}, status=422)
        staff = Account.objects.get(roles=["admin"])
        api(
            self.admin,
            ADMIN,
            self.request | dict(reference=staff.pk.hex[:10]),
            status=404,
        )
        Session.objects.filter(owner=self.owner).update(sms_verified=False)
        api(self.admin, ADMIN, self.request, status=422)
        self.assertFalse(TutorInvite.objects.exists())

    def test_expired_sms_session_rejected_even_before_cleanup(self):
        sessions = Session.objects.filter(owner=self.owner)
        sessions.update(expires=now() - timedelta(minutes=1))
        result = api(self.admin, ADMIN, self.request, status=422)
        self.assertIn("session active", result["message"])
        self.assertNotIn(self.owner.phone, str(result))
        self.assertNotIn(str(self.owner.pk), str(result))
        self.assertFalse(TutorInvite.objects.exists())
        sessions.update(expires=now() + timedelta(minutes=5))
        self.assertEqual(api(self.admin, ADMIN, self.request)["state"], "pending")
