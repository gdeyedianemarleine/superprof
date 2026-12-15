"""Confidentialité du rapprochement et contrôle des accès des équipes."""

from datetime import timedelta
from unittest.mock import patch
from django.test import TransactionTestCase, Client, override_settings
from . import test_supervision as base
from .models import Account, Booking, Event, Session


class AccessChecks(TransactionTestCase):
    setUp = base.Supervision.setUp
    request = base.Supervision.request
    connect = base.Supervision.connect
    reserve = base.Supervision.reserve
    quote_data = base.Supervision.quote_data
    act = base.Supervision.act

    def prepare(self):
        Account.objects.filter(name="Awa K.").update(name="Awa Koné")
        self.reserve(planned=True)
        self.teacher = Booking.objects.get().tutor
        self.contact = self.path + "/contact"

    def confirm(self):
        self.prepare()
        self.act(self.t, "accept", arrivalConfirmed=True)

    def test_contact_is_a_private_explicit_read(self):
        self.prepare()
        self.request(self.p, self.contact, status=403)
        self.assertFalse(self.request(self.p, "bookings")[0]["can_contact"])
        self.act(self.t, "accept", arrivalConfirmed=True)
        for outsider in (
            self.other,
            self.connect(7, "admin"),
            self.connect(3, "support"),
        ):
            self.request(outsider, self.contact, status=404)
        self.request(self.t, self.contact, status=403)
        self.assertEqual(
            self.request(self.p, self.contact),
            dict(name="Awa Koné", phone=self.teacher.phone),
        )
        for who in (self.p, self.t):
            for path in ("bookings", "alerts"):
                out = str(self.request(who, path))
                self.assertNotIn(self.teacher.phone, out)
                self.assertNotIn("Koné", out)
        self.assertEqual(
            Event.objects.filter(action="Consultation des coordonnées").count(), 1
        )
        self.act(self.p, "cancel", reason="Indisponible")
        self.request(self.p, self.contact, status=403)

    def test_counter_is_not_consent(self):
        self.prepare()
        self.act(self.t, "counter", start=(self.start + timedelta(hours=1)).isoformat())
        self.request(self.p, self.contact, status=403)
        self.act(self.p, "accept", arrivalConfirmed=True)
        self.request(self.p, self.contact)
        self.act(self.t, "block", reason="Protection")
        self.request(self.p, self.contact, status=403)

    def test_access_expires_or_is_revoked(self):
        self.confirm()
        with patch("core.lessons.now", return_value=self.start + timedelta(minutes=90)):
            self.request(self.p, self.contact, status=403)
        for attrs in (dict(active=False), dict(approved=False)):
            Account.objects.filter(pk=self.teacher.pk).update(**attrs)
            self.request(self.p, self.contact, status=403)
            Account.objects.filter(pk=self.teacher.pk).update(
                active=True, approved=True, fixture=True
            )
        for state in ("Terminée", "À valider", "Expirée", "En revue", "Refusée"):
            Booking.objects.update(state=state)
            self.request(self.p, self.contact, status=403)

    def test_only_parent_can_request_without_moving_the_lesson(self):
        self.prepare()
        self.act(self.p, "online_request", 409)
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.act(self.t, "online_request", 409)
        self.act(self.t, "online_reply", 409, interested=True)
        self.act(self.p, "online_request")
        self.act(self.p, "online_request", 409)
        self.act(self.p, "online_reply", 409, interested=True)
        self.act(self.t, "online_reply", 422, interested="oui")
        self.assertTrue(self.request(self.t, "bookings")[0]["can_reply_online"])
        before = Booking.objects.get()
        self.act(self.t, "online_reply", interested=True)
        after = Booking.objects.get()
        self.assertEqual(before.meeting, after.meeting)
        self.assertEqual(before.start, after.start)
        row = self.request(self.p, "bookings")[0]
        self.assertEqual(
            (row["mode"], row["online_request"], row["price"]["total"]),
            ("home", "interested", 5000),
        )
        self.act(self.p, "online_withdraw")
        self.act(self.t, "online_reply", 409, interested=False)
        self.assertEqual(Booking.objects.get().online_request, "withdrawn")

    def test_online_decline_and_window(self):
        self.confirm()
        with patch("core.lessons.now", return_value=self.start):
            self.act(self.p, "online_request", 409)
        self.act(self.p, "online_request")
        self.act(self.t, "online_reply", interested=False)
        self.assertEqual(
            self.request(self.p, "bookings")[0]["online_request"], "declined"
        )
        self.act(self.p, "online_request", 409)

    @override_settings(
        CACHES={
            "default": {
                "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
                "LOCATION": "staff-login9",
            }
        }
    )
    def test_staff_access_requires_membership_and_gateway(self):
        user = Account.objects.create(phone="+2250100009191", roles=["support"])
        client = Client()
        body = dict(phone=user.phone, code="123456", role="admin")
        with patch("core.sms.verify", return_value=True), patch(
            "core.sms.gateway_configured", return_value=True
        ):
            self.request(client, "auth/verify", body, 403)
            self.request(client, "auth/verify", dict(body, role="support"))
            self.request(client, "admin/accounts", status=403)
            self.request(client, "admin/finance", status=403)
            self.request(client, "admin/tickets")
            Account.objects.filter(pk=user.pk).update(roles=["verifier"])
            self.request(client, "admin/tickets", status=401)
        with patch("core.sms.verify", return_value=False):
            self.request(client, "auth/verify", dict(body, role="verifier"), 403)
        self.assertFalse(Session.objects.filter(owner=user, role="admin").exists())

    def test_real_profile_never_visible_to_demo_household(self):
        self.confirm()
        Account.objects.filter(pk=self.teacher.pk).update(fixture=False)
        self.request(self.p, self.contact, status=404)
        self.assertFalse(self.request(self.p, "bookings"))
        self.assertFalse(self.request(self.t, "bookings"))
        self.assertNotIn(
            self.teacher.name, str(self.request(self.p, "searches", self.filters))
        )
        self.assertNotIn(
            str(self.teacher.pk),
            str(self.request(self.connect(2, "verifier"), "admin/applications")),
        )

    def test_staff_provisioning_cannot_promote_existing_account(self):
        from django.core.management import call_command, CommandError
        from io import StringIO

        name = "core.management.commands.provision_staff"
        out = StringIO()
        with patch(name + ".gateway_configured", return_value=False):
            with self.assertRaises(CommandError):
                call_command("provision_staff", "admin", stdout=out)
        with patch(name + ".gateway_configured", return_value=True), patch(
            name + ".getpass", return_value="0100009192"
        ):
            call_command("provision_staff", "support", stdout=out)
            with self.assertRaises(CommandError):
                call_command("provision_staff", "admin", stdout=out)
        self.assertEqual(Account.objects.get(phone="+2250100009192").roles, ["support"])
        self.assertNotIn("0100009192", out.getvalue())

    def test_verification_queue_reassigned_in_same_scope(self):
        from .verification import reassign_pending

        teacher = Account.objects.get(name="Awa K.")
        Account.objects.filter(pk=teacher.pk).update(
            approved=False, reason="En vérification"
        )
        Account.objects.filter(roles=["verifier"]).update(active=False)
        Account.objects.create(phone="internal", roles=["verifier"])
        reassign_pending()
        teacher.refresh_from_db()
        self.assertIsNone(teacher.reviewer_id)
        replacement = Account.objects.create(
            phone="demo", roles=["verifier"], fixture=True
        )
        reassign_pending()
        teacher.refresh_from_db()
        self.assertEqual(teacher.reviewer_id, replacement.pk)
        self.assertEqual(teacher.version, 3)
