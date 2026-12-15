"""Recette boîte noire de la chaîne parent / répétiteur, avec données fictives."""

import json
from datetime import timedelta, timezone
from unittest.mock import patch
from uuid import uuid4

from django.core.management import call_command
from django.test import Client, TransactionTestCase
from django.utils.timezone import now

from .management.commands.simulate import tick
from .models import Allocation, Booking, Event, Presence, Reminder, Ticket
from .tasks import cleanup


class Supervision(TransactionTestCase):
    def request(self, client, path, data=None, status=200, key=None, method=None):
        response = client.generic(
            method or ("GET" if data is None else "POST"),
            "/api/v1/" + path,
            data=json.dumps(data) if data is not None else "",
            content_type="application/json",
            HTTP_X_MINPROF="1",
            HTTP_IDEMPOTENCY_KEY=key or str(uuid4()),
        )
        self.assertEqual(response.status_code, status, (path, response.content[:300]))
        self.assertIn("no-store", response.headers["Cache-Control"])
        return response.json()

    def connect(self, index, role):
        c = Client()
        self.request(c, "auth/demo", {"role": role, "account": index})
        return c

    def setUp(self):
        call_command("demo")
        tick(True)
        self.p = self.connect(0, "parent")
        self.other = self.connect(4, "parent")
        self.t = self.connect(1, "teacher")
        self.child = self.request(self.p, "household/learners")[0]
        self.filters = dict(
            home=self.request(self.p, "addresses")[0]["id"],
            grade="3e",
            subject="Physique-chimie",
            duration=90,
            budget=5000,
            radius=2000,
        )
        self.goal = "Identifier les trois états de la matière"
        self.start = (now() + timedelta(days=3)).replace(
            hour=10, minute=0, second=0, microsecond=0
        )

    def quote_data(self, planned=False):
        filters = dict(self.filters)
        if planned:
            filters.update(start=self.start.isoformat())
        s = self.request(self.p, "searches", filters)
        self.assertEqual(len(s["items"]), 1)
        return dict(
            search=s["id"],
            offer=s["items"][0]["id"],
            child=self.child["id"],
            objective=self.goal,
        )

    def reserve(self, planned=False):
        q = self.request(self.p, "quotes", self.quote_data(planned))
        self.assertEqual(q["price"]["total"], 5000)
        b = self.request(
            self.p, "bookings", dict(quote=q["id"], child=self.child["id"])
        )
        self.path = "bookings/" + b["id"]

    def act(self, client, action, status=200, **kwargs):
        return self.request(
            client,
            self.path + "/actions",
            dict(action=action, version=Booking.objects.get().version, **kwargs),
            status,
        )

    def test_objective_identity_and_minimisation(self):
        data = self.quote_data()
        outsider = self.request(self.other, "household/learners")[0]
        self.request(self.p, "quotes", dict(data, child=outsider["id"]), 404)
        self.request(self.p, "quotes", dict(data, objective="é" * 161), 422)
        q = self.request(self.p, "quotes", dict(data, objective="é" * 160))
        sibling = self.request(
            self.p, "household/learners", dict(nickname="Filo", grade="3e")
        )
        self.request(self.p, "bookings", dict(quote=q["id"], child=sibling["id"]), 409)
        self.assertFalse(Booking.objects.exists())
        self.reserve()
        before = self.request(self.t, "bookings")[0]
        for marker in (self.goal, self.child["id"], self.child["nickname"]):
            self.assertNotIn(marker, str(before))
        self.assertEqual(self.request(self.other, "bookings"), [])
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.assertEqual(self.request(self.t, "bookings")[0]["objective"], self.goal)
        self.assertNotIn(self.goal, str(self.request(self.t, "alerts")))

    def test_block_cuts_contact_and_address(self):
        self.reserve(planned=True)
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.assertTrue(Reminder.objects.exists())
        with patch("core.lessons.now", return_value=self.start):
            self.request(self.t, self.path + "/meeting")
            self.act(self.p, "block", reason="Demande de protection")
            self.request(self.t, self.path + "/meeting", status=403)
        self.assertEqual(Booking.objects.get().state, "En revue")
        self.act(self.t, "delay", 409, minutes=5)
        self.act(self.t, "message", 409, text="Message")
        self.assertFalse(Reminder.objects.exists())
        self.assertIsNotNone(Ticket.objects.get().agent)
        self.assertNotIn("Demande de protection", str(self.request(self.t, "bookings")))

    def test_consent_withdrawal(self):
        data = self.quote_data()
        self.request(self.t, "consents", dict(purpose="gps", granted=False))
        self.assertFalse(Presence.objects.filter(tutor__name="Awa K.").exists())
        self.assertEqual(
            self.request(self.p, "searches/" + data["search"])["items"], []
        )
        self.request(self.t, "me/presence", {}, 403)
        self.request(self.other, "searches/" + data["search"], status=404)
        self.quote_data(planned=True)

    def test_utc_and_revalidation(self):
        day = self.start.date().isoformat()
        self.request(
            self.t,
            "me/calendar",
            dict(
                version=self.request(self.t, "me")["calendar_version"],
                calendar={day: [[600, 690]]},
            ),
            method="PUT",
        )
        local = self.start.astimezone(timezone(timedelta(hours=3)))
        lookup = self.request(
            self.p, "searches", dict(self.filters, start=local.isoformat())
        )
        self.assertEqual(len(lookup["items"]), 1)
        self.reserve(planned=True)
        self.act(self.t, "accept", 422, arrivalConfirmed="false")
        self.request(
            self.t,
            "me/calendar",
            dict(
                version=self.request(self.t, "me")["calendar_version"],
                calendar={day: []},
            ),
            method="PUT",
        )
        self.act(self.t, "accept", 409, arrivalConfirmed=True)
        self.assertFalse(Allocation.objects.exclude(reserved=None).exists())

    def finish(self, remind):
        self.reserve()
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.act(self.t, "depart")
        self.act(self.t, "arrive")
        self.act(self.t, "start", code=self.act(self.p, "pin")["code"])
        report = dict(
            acquis="État solide",
            difficultés="Gaz",
            devoirs="Classer",
            suite="Température",
            durée="90",
            observation="avec_indice",
            exercise="Classer la glace",
        )
        self.act(self.t, "report", 422, **report)
        self.act(self.t, "report", **report, correction="Solide")
        self.act(self.p, "finish", 422, reminder="false")
        self.act(self.p, "finish", reminder=remind)
        b = Booking.objects.get()
        self.assertEqual(b.followup_at, b.closed + timedelta(days=7))
        return b.followup_at

    def test_opt_out_and_unique_result(self):
        due = self.finish(False)
        self.assertFalse(Reminder.objects.exists())
        with patch(
            "django.utils.timezone.now", return_value=due - timedelta(seconds=1)
        ):
            self.p = self.connect(0, "parent")
            self.act(self.p, "followup", 409, result="seul")
        with patch("django.utils.timezone.now", return_value=due):
            self.p = self.connect(0, "parent")
            self.t = self.connect(1, "teacher")
            self.act(self.t, "followup", 409, result="seul")
            self.act(self.p, "followup", 422, result="invalide")
            self.act(self.p, "followup", result="seul")
            self.act(self.p, "followup", 409, result="a_reprendre")
            self.assertEqual(self.request(self.p, "bookings")[0]["result"], "seul")

    def test_opt_in_one_private_reminder(self):
        due = self.finish(True)
        reminder = Reminder.objects.get()
        self.assertEqual(reminder.due, due)
        self.assertEqual(reminder.recipient, Booking.objects.get().quote.parent)
        with patch("core.tasks.now", return_value=due):
            cleanup()
            cleanup()
        event = Event.objects.get(action=reminder.label)
        self.assertEqual(event.recipient, reminder.recipient)
        self.assertNotIn(self.goal, event.action)

    def test_pair_protection(self):
        self.reserve(planned=True)
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.start += timedelta(days=1)
        self.reserve(planned=True)
        current = Booking.objects.get(pk=self.path.split("/")[-1])
        self.request(
            self.p,
            self.path + "/actions",
            dict(action="block", version=current.version, reason="Protection"),
        )
        self.assertEqual(Booking.objects.filter(state="En revue").count(), 2)
        self.assertFalse(Reminder.objects.exists())
        self.assertEqual(Ticket.objects.count(), 1)
        self.assertEqual(Allocation.objects.count(), 1)

    def test_private_stream(self):
        from asgiref.sync import async_to_sync
        from asgiref.testing import ApplicationCommunicator
        from .asgi import application
        from .models import Search

        sid = self.quote_data()["search"]
        expiry = Search.objects.get(pk=sid).expires

        async def snapshot(client):
            cookie = ("minprof=" + client.cookies["minprof"].value).encode()
            scope = dict(
                type="websocket",
                path="/events",
                headers=[(b"origin", b"http://localhost"), (b"cookie", cookie)],
            )
            stream = ApplicationCommunicator(application, scope)
            await stream.send_input(dict(type="websocket.connect"))
            self.assertEqual(
                (await stream.receive_output(timeout=4))["type"], "websocket.accept"
            )
            await stream.send_input(
                dict(type="websocket.receive", text=json.dumps(dict(id=sid)))
            )
            msg = await stream.receive_output(timeout=4)
            await stream.send_input(dict(type="websocket.disconnect", code=1000))
            await stream.wait()
            return msg

        self.assertEqual(async_to_sync(snapshot)(self.other)["code"], 4403)
        own = json.loads(async_to_sync(snapshot)(self.p)["text"])
        self.assertEqual(own["id"], sid)
        self.assertEqual(Search.objects.get(pk=sid).expires, expiry)
        for field in [
            "lat",
            "lon",
            "instructions",
            "child",
            "nickname",
            "point",
            "objective",
        ]:
            self.assertNotIn(field, own["items"][0])

    def test_privacy_is_personal(self):
        second = self.connect(0, "parent")
        second_id = self.request(second, "me")["session_id"]
        route = "me/sessions/" + second_id
        self.request(self.other, route, {}, 404, method="DELETE")
        self.request(self.p, route, {}, method="DELETE")
        self.request(second, "me", status=401)
        kind = {"kind": "export"}
        code = self.request(self.p, "me/privacy/challenge", kind)["localCode"]
        data = dict(kind, code=code)
        self.request(self.other, "me/privacy", data, 422)
        self.request(self.p, "me/privacy", dict(data, kind="fermeture"), 422)
        case = self.request(self.p, "me/privacy", data)
        self.request(self.p, "me/privacy", data, 422)
        self.assertEqual(self.request(self.other, "me/privacy")["requests"], [])
        self.request(self.p, "admin/privacy", status=403)
        staff = self.connect(3, "support")
        self.assertEqual(self.request(staff, "admin/privacy")[0]["id"], case["id"])

    def test_landmark(self):
        data = dict(
            area="Cocody",
            label="Lieu de test",
            instructions="Repère privé",
            confirmed=True,
        )
        self.request(self.p, "addresses", dict(data, landmark="angre-place"), 422)
        home = self.request(self.p, "addresses", dict(data, landmark="cocody-place"))
        self.assertNotIn("Repère privé", str(self.request(self.p, "addresses")))
        filters = dict(self.filters, home=home["id"])
        self.request(self.other, "searches", filters, 404)
        search = self.request(self.p, "searches", filters)
        self.assertNotIn("Repère privé", str(search))

    def test_support_closure_cannot_restore_contact(self):
        self.reserve()
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.act(self.p, "block", reason="Demande de mise en sécurité")
        ticket = Ticket.objects.get()
        route = f"admin/tickets/{ticket.pk}"
        support = self.connect(3, "support")
        body = dict(
            state="Clôturé", version=ticket.version, decision="Traitement confidentiel"
        )
        self.request(self.t, route, body, 403)
        self.request(support, route, dict(body, version=ticket.version + 1), 409)
        self.assertTrue(Allocation.objects.exists())
        self.request(support, route, body)
        self.request(support, route, body, 409)
        self.assertFalse(Allocation.objects.exists())
        b = Booking.objects.get()
        self.assertEqual(b.state, "Clôturée par assistance")
        self.assertFalse(b.meeting or b.pin)
        self.assertNotIn(body["decision"], str(self.request(self.t, "bookings")))
        self.request(self.t, self.path + "/meeting", status=403)
        self.request(self.t, self.path + "/messages", status=403)
        self.act(self.t, "message", 409, text="Message")
        self.assertEqual(self.request(self.p, "searches", self.filters)["items"], [])
