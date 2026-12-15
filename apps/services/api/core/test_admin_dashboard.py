from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from unittest.mock import patch

from django.db import connections, transaction
from django.test import Client, TransactionTestCase

from . import tests
from .common import open_box
from .models import Account, Booking, Event, Presence, Session, Ticket
from .urls import login

REASON = "Dossier sensible examiné par le responsable habilité."
BASE = "admin/accounts"


def route(account):
    return f"{BASE}/{account.pk}/actions"


def action(name, version=1, **kwargs):
    return dict(action=name, version=version, reason=REASON, **kwargs)


@transaction.atomic
def internal(account, verified):
    client = Client()
    client.cookies["minprof"] = login(account, "admin", sms_verified=verified)["token"]
    return client


class AccountDashboard(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.actor = Account.objects.get(roles=["admin"])
        self.parent = Account.objects.get(name="Mariam K.")
        self.awa = Account.objects.get(name="Awa K.")
        self.support = Account.objects.get(roles=["support"])
        self.real = Account.objects.create(phone="+2250100000100", roles=["parent"])

    def test_selective_revocation(self):
        tests.login(0, "parent")
        path = f"{BASE}/{self.parent.pk}/sessions"
        tests.api(self.p, path, status=403)
        tests.api(self.admin, f"{BASE}/{self.actor.pk}/sessions", status=404)
        rows = tests.api(self.admin, path)["items"]
        self.assertGreaterEqual(len(rows), 2)
        self.assertEqual(set(rows[0]), {"reference", "role", "created", "expires"})
        for session in Session.objects.filter(owner=self.parent):
            self.assertNotIn(str(session.pk), str(rows))
            self.assertNotIn(session.digest, str(rows))
        request = action("revoke_one", session=rows[0]["reference"])
        tests.api(self.admin, route(self.awa), request, status=409)
        result = tests.api(self.admin, route(self.parent), request)
        self.assertEqual(result["sessions"], len(rows) - 1)
        self.assertEqual(tests.api(self.admin, path)["items"], rows[1:])
        tests.api(self.admin, route(self.parent), request, status=409)
        history = tests.api(self.admin, f"{BASE}/{self.parent.pk}/history")
        self.assertEqual(history[0]["operation"], "Session individuelle révoquée")
        self.assertNotIn(request["session"], str(history))

    def test_personnel_and_redacted_history(self):
        path = f"{BASE}/{self.support.pk}/history"
        for client in (self.p, tests.login(3, "support")):
            tests.api(client, path, status=403)
        for target in (self.real, self.actor):
            tests.api(self.admin, f"{BASE}/{target.pk}/history", status=404)
        tests.api(self.admin, BASE + "?scope=bad", status=422)
        staff = tests.api(self.admin, BASE + "?scope=staff")["items"]
        self.assertIn(str(self.support.pk), [a["id"] for a in staff])
        self.assertTrue(all(set(a["roles"]) <= {"support", "verifier"} for a in staff))
        Event.objects.create(actor=self.actor, resource=self.support.pk, action=REASON)
        self.assertEqual(tests.api(self.admin, path), [])
        tests.api(self.admin, route(self.support), action("grant", role="verifier"))
        dual = tests.api(self.admin, BASE + "?scope=dual")["items"]
        self.assertIn(str(self.support.pk), [a["id"] for a in dual])
        history = tests.api(self.admin, path)
        self.assertEqual(
            [e["operation"] for e in history], ["Accès vérification accordé"]
        )
        self.assertNotIn(REASON, str(history))
        self.assertNotIn(self.actor.phone, str(history))

    def test_pagination_filters_no_personal_data(self):
        Account.objects.bulk_create(
            [
                Account(phone=str(i), roles=["parent"], active=False, fixture=True)
                for i in range(21)
            ]
        )
        path = BASE + "?role=parent&status=suspended"
        first = tests.api(self.admin, path)
        last = tests.api(self.admin, path + "&page=2")
        self.assertEqual(
            (first["pages"], first["total"], len(first["items"])), (2, 21, 20)
        )
        self.assertEqual(len(last["items"]), 1)
        self.assertNotIn(last["items"][0], first["items"])
        for prefix in [self.parent.pk.hex[:8].upper(), str(self.parent.pk)]:
            found = tests.api(self.admin, BASE + "?status=active&q=" + prefix)
            self.assertEqual(found["total"], 1)
            row = found["items"][0]
            self.assertEqual(
                set(row),
                {"id", "version", "roles", "active", "approved", "fixture", "sessions"},
            )
            self.assertEqual(row["id"], str(self.parent.pk))
            self.assertEqual(row["sessions"], 1)
            self.assertNotIn(self.parent.phone, str(found))
            self.assertNotIn(self.parent.name, str(found))
        for query in (
            "page=0",
            "page=1&page=2",
            "q=abc",
            "q=zzzz",
            "role=admin",
            "status=bad",
            "phone=1234",
        ):
            tests.api(self.admin, BASE + "?" + query, status=422)

    @patch("core.sms.gateway_configured", return_value=True)
    def test_boundaries(self, gateway):
        for client in (
            self.p,
            self.teacher,
            tests.login(2, "verifier"),
            tests.login(3, "support"),
        ):
            tests.api(client, BASE, status=403)
            tests.api(client, route(self.parent), action("suspend"), 403)
        real_admin = Account.objects.create(phone="+2250100000101", roles=["admin"])
        other = Account.objects.create(
            phone="2222", fixture=True, roles=["admin", "support"]
        )
        for target in (self.real, self.actor, other, real_admin):
            self.assertFalse(
                tests.api(self.admin, BASE + "?q=" + str(target.pk))["items"]
            )
            tests.api(self.admin, route(target), action("suspend"), 404)
        weak = internal(real_admin, False)
        tests.api(weak, BASE, status=403)
        tests.api(weak, route(self.real), action("suspend"), 403)
        strong = internal(real_admin, True)
        self.assertEqual(
            [row["id"] for row in tests.api(strong, BASE)["items"]], [str(self.real.pk)]
        )
        tests.api(strong, route(self.parent), action("suspend"), 404)
        tests.api(strong, route(self.real), action("suspend"))
        self.real.refresh_from_db()
        self.assertFalse(self.real.active)

    def test_suspension_safeguards_sessions_bookings_and_private_reason(self):
        booked = self.reserve()
        tests.api(
            self.teacher,
            booked + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        changed = tests.api(self.admin, route(self.awa), action("suspend"))
        self.assertEqual(
            (changed["version"], changed["active"], changed["sessions"]), (2, False, 0)
        )
        self.assertFalse(Presence.objects.filter(tutor=self.awa).exists())
        self.assertFalse(Session.objects.filter(owner=self.awa).exists())
        tests.api(self.teacher, "me", status=401)
        booking = Booking.objects.get()
        self.assertEqual((booking.state, booking.meeting), ("En revue", ""))
        self.assertTrue(Ticket.objects.filter(booking=booking).exists())
        event = Event.objects.get(
            action="Compte suspendu", resource=self.awa.pk, actor=self.actor
        )
        private = Event.objects.get(resource=event.pk, recipient=None)
        self.assertEqual(
            open_box(private.action.removeprefix("Motif compte "))["reason"], REASON
        )
        self.assertFalse(Event.objects.filter(action__contains=REASON).exists())
        self.assertNotIn(REASON, str(tests.api(self.admin, "admin/audit")))
        tests.api(self.admin, route(self.awa), action("reactivate"), 409)
        restored = tests.api(self.admin, route(self.awa), action("reactivate", 2))
        self.assertTrue(restored["active"])
        tests.api(self.teacher, "me", status=401)
        tests.api(tests.login(1, "teacher"), "me")
        self.assertEqual(Booking.objects.get().state, "En revue")

    def test_demo_cannot_affect_a_real_participant(self):
        self.reserve()
        self.parent.fixture = False
        self.parent.save(update_fields=["fixture"])
        before = Booking.objects.get()
        tests.api(self.admin, route(self.awa), action("suspend"), 409)
        self.awa.refresh_from_db()
        self.assertTrue(self.awa.active)
        self.assertEqual(Booking.objects.get().state, before.state)
        self.assertFalse(Ticket.objects.exists())
        self.assertFalse(Event.objects.filter(action="Compte suspendu").exists())
        tests.api(self.teacher, "me")

    def test_separate_roles_and_revoke(self):
        for target in (self.parent, self.awa):
            tests.api(self.admin, route(target), action("grant", role="support"), 403)
        staff = tests.login(3, "support")
        path = route(self.support)
        tests.api(self.admin, path, action("grant", role="admin"), 403)
        tests.api(self.admin, path, action("remove", role="support"), 409)
        tests.api(self.admin, path, action("grant", role="verifier", extra=True), 422)
        tests.api(self.admin, path, action("suspend", True), 422)
        tests.api(self.admin, path, action("suspend") | {"reason": "court"}, 422)
        granted = tests.api(self.admin, path, action("grant", role="verifier"))
        self.assertEqual(granted["roles"], ["support", "verifier"])
        tests.api(staff, "me", status=401)
        verifier = tests.login(3, "verifier")
        removed = tests.api(self.admin, path, action("remove", 2, role="verifier"))
        self.assertEqual(removed["roles"], ["support"])
        tests.api(verifier, "me", status=401)
        staff = tests.login(3, "support")
        revoked = tests.api(self.admin, path, action("revoke", 3))
        self.assertEqual((revoked["active"], revoked["sessions"]), (True, 0))
        tests.api(staff, "me", status=401)

    def test_parallel_updates_one_winner(self):
        other = Account.objects.create(phone="2222", fixture=True, roles=["admin"])
        clients = [self.admin, internal(other, False)]
        barrier = Barrier(2)

        def attempt(client):
            try:
                barrier.wait(timeout=10)
                return client.post(
                    "/api/v1/" + route(self.parent),
                    action("revoke"),
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(attempt, clients)), [200, 409])
        self.assertEqual(
            Event.objects.filter(
                action="Sessions révoquées", resource=self.parent.pk
            ).count(),
            1,
        )
