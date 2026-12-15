from django.test import TransactionTestCase, Client
from django.core.management import call_command
from unittest.mock import patch
from concurrent.futures import ThreadPoolExecutor
from django.db import connections
from .management.commands.simulate import tick
from .lessons import *
import uuid


def api(client, path, data=None, status=200, key=None, method=None):
    method = method or ("post" if data is not None else "get")
    res = getattr(client, method)(
        "/api/v1/" + path,
        **(
            dict(data=data, content_type="application/json") if data is not None else {}
        ),
        HTTP_X_MINPROF="1",
        HTTP_IDEMPOTENCY_KEY=key or str(uuid.uuid4())
    )
    assert res.status_code == status, (path, res.status_code, res.content)
    return res.json()


def login(i, role):
    c = Client()
    api(c, "auth/demo", dict(account=i, role=role))
    return c


class Pilot(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        tick(True)
        self.p = login(0, "parent")
        self.other = login(4, "parent")
        self.teacher = login(1, "teacher")
        self.live = api(self.teacher, "me")["presence"]["id"]
        self.filters = dict(
            home=api(self.p, "addresses")[0]["id"],
            subject="Physique-chimie",
            grade="3e",
            duration=90,
            radius=5000,
            budget=10000,
        )

    def search(self, **kw):
        return api(self.p, "searches", self.filters | kw)

    def reserve(self, c=None, **kw):
        c = c or self.p
        s = api(
            c, "searches", self.filters | dict(home=api(c, "addresses")[0]["id"]) | kw
        )
        q = api(c, "quotes", dict(search=s["id"], offer=s["items"][0]["id"]))
        d = dict(quote=q["id"], child=api(c, "household/learners")[0]["id"])
        key = str(uuid.uuid4())
        b = api(c, "bookings", d, key=key)
        assert api(c, "bookings", d, key=key) == b
        api(c, "bookings", d | dict(extra=1), 409, key)
        return "bookings/" + b["id"]

    def test_Cocody_R01_R02_R05_R07_R20(self):
        s = self.search()
        assert [x["name"] for x in s["items"]] == ["Awa K.", "Jean M."]
        assert (
            "POINT" not in str(s)
            and "5.35" not in str(s)
            and "instructions" not in str(s)
        )
        assert self.search(budget=5000)["items"][0]["price"]["total"] == 5000
        assert self.search(budget=4900)["items"] == []
        path = "me/presence/" + self.live
        api(
            self.teacher,
            path,
            dict(seq=0, measured=now().isoformat(), accuracy=10),
            409,
            method="put",
        )
        api(self.teacher, path, {}, method="delete")
        assert api(self.p, "searches/" + s["id"])["items"][0]["name"] == "Jean M."
        api(self.teacher, path, {}, 404, method="put")
        api(self.other, "searches/" + s["id"], status=404)

    def test_R03_R04(self):
        from django.db import connection
        from django.contrib.gis.geos import GEOSGeometry

        p = Presence.objects.get(pk=self.live)
        for dist, found in [(5000, True), (5001, False)]:
            with connection.cursor() as c:
                c.execute(
                    "select ST_AsEWKT(ST_Project('POINT(-3.99 5.35)'::geography,%s,0))",
                    [dist],
                )
                p.point = GEOSGeometry(c.fetchone()[0])
            p.save()
            assert bool(self.search(budget=5000)["items"]) == found
        for age in [89, 90]:
            with patch("core.geo.now", return_value=p.measured + sec(age)):
                assert bool(self.search()["items"]) == (age == 89)

    def test_parent_replacement(self):
        previous = self.reserve()
        ref = previous.split("/")[-1]
        booking = Booking.objects.get(pk=ref)
        api(self.p, "searches", dict(self.filters, replacement=ref), 404)
        api(
            self.p,
            previous + "/actions",
            dict(action="cancel", version=1, reason="Indisponible"),
        )
        other_home = api(self.other, "addresses")[0]["id"]
        api(
            self.other,
            "searches",
            dict(self.filters, home=other_home, replacement=ref),
            404,
        )
        api(self.p, "searches", dict(self.filters, replacement=ref, duration=60), 422)
        result = self.search(replacement=ref)
        self.assertTrue(result["items"])
        for response in (result, api(self.p, "searches/" + result["id"])):
            self.assertNotIn(
                str(booking.tutor_id), [row["tutor"] for row in response["items"]]
            )
        api(
            self.p,
            "quotes",
            dict(search=result["id"], offer=str(booking.quote.offer_id)),
            409,
        )
        api(self.p, "quotes", dict(search=result["id"], offer=result["items"][0]["id"]))

    def test_R06_R08_R10(self):
        Presence.objects.all().delete()
        start = (now() + mins(2880)).replace(hour=10)
        b = self.reserve(start=start.isoformat())
        api(
            self.teacher,
            b + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        for x, status in [(61, 403), (60, 200)]:
            with patch("core.lessons.now", return_value=start - mins(x)):
                api(self.teacher, b + "/meeting", status=status)
        api(
            self.p,
            b + "/actions",
            dict(action="cancel", version=2, reason="Indisponible"),
        )
        api(self.teacher, b + "/meeting", status=403)

    def test_R09(self):
        bookings = [self.reserve(), self.reserve(self.other)]

        def accept(path):
            try:
                return self.teacher.post(
                    "/api/v1/" + path + "/actions",
                    dict(action="accept", version=1, arrivalConfirmed=True),
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                    HTTP_IDEMPOTENCY_KEY=str(uuid.uuid4()),
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(2) as pool:
            self.assertEqual(sorted(pool.map(accept, bookings)), [200, 409])
        assert Allocation.objects.exclude(reserved=None).count() == 1

    def test_R11_R12(self):
        b = self.reserve()
        assert Event.objects.filter(action=WAIT).count() == 1
        p, t = self.p, self.teacher
        api(self.other, b + "/meeting", status=404)
        api(t, b + "/meeting", status=403)

        def act(c, x, status=200, **kw):
            return api(
                c,
                b + "/actions",
                dict(action=x, version=Booking.objects.get().version, **kw),
                status,
            )

        act(t, "accept", arrivalConfirmed=True)
        Presence.objects.all().delete()
        assert api(t, b + "/meeting")["instructions"]
        act(t, "depart")
        act(t, "arrive")
        pin = act(p, "pin")["code"]
        act(t, "start", 422, code="wrong")
        act(t, "start", code=pin)
        act(t, "start", 409, code=pin)
        act(
            t, "report", acquis="A", difficultés="B", devoirs="C", suite="D", durée="90"
        )
        act(p, "finish")
        act(p, "paid")
        act(t, "received")
        act(p, "review", rating=5, text="Excellent")
        assert api(p, "bookings")[0]["payment"] == "Réception confirmée"
        assert api(self.other, "bookings") == []

    def test_private(self):
        doc = Document.objects.create(
            owner=Account.objects.get(name="Awa K."),
            kind="Diplôme",
            data=cipher.encrypt(b"%PDF-1.7\n%%EOF"),
        )
        api(self.p, "documents/" + str(doc.id), status=403)
        api(login(2, "verifier"), "documents/" + str(doc.id))
        api(self.other, "searches", self.filters, 404)

    def test_R18(self):
        p = Presence.objects.get(pk=self.live)
        Presence.objects.filter(tutor__name="Jean M.").update(point=p.point)
        first, second = self.search()["items"]
        assert (
            first["estimated"]
            and second["estimated"]
            and first["price"]["total"] < second["price"]["total"]
        )

    def test_gps(self):
        path = "me/presence/" + self.live
        sample = dict(
            seq=9, lat=5.35, lon=-3.99, accuracy=10, measured=now().isoformat()
        )
        for kw in [
            dict(accuracy=0),
            dict(accuracy=151),
            dict(measured=(now() + sec(6)).isoformat()),
            dict(measured=(now() - sec(46)).isoformat()),
        ]:
            api(self.teacher, path, sample | kw, 422, method="put")
        Presence.objects.filter(pk=self.live).update(measured=now() - sec(31))
        api(self.teacher, path, sample, method="put")
        api(self.teacher, path, sample | dict(seq=8), 409, method="put")
        api(self.teacher, "consents", dict(purpose="gps", granted=False))
        api(self.teacher, path, sample, 404, method="put")

    def test_otp(self):
        cache.delete_many(
            [
                "otp" + digest("+2250100000000"),
                "smsotp" + digest("+2250100000000"),
                "delayotp" + digest("+2250100000000"),
                "tryotp" + digest("+2250100000000"),
            ]
        )
        user = Client()
        d = dict(phone="0100000000", role="parent")
        code = api(user, "auth/challenges", d)["localCode"]
        api(user, "auth/challenges", d, 429)
        api(user, "auth/verify", d | dict(code=code))
        api(user, "auth/verify", d | dict(code=code), 422)
        assert not api(user, "addresses")
        api(user, "auth/logout", {})
        api(user, "me", status=401)

    def test_R19(self):
        u = Account.objects.get(name="Mariam K.")
        u.roles.append("teacher")
        u.save()
        sid = self.search()["id"]
        old = self.p.cookies["minprof"].value
        api(self.p, "auth/role", dict(role="teacher"))
        api(self.p, "addresses", status=403)
        api(self.p, "searches/" + sid, status=403)
        assert not Search.objects.filter(pk=sid).exists()
        self.p.cookies["minprof"] = old
        api(self.p, "me", status=401)

    def test_stream(self):
        from asgiref.sync import async_to_sync, sync_to_async
        from asgiref.testing import ApplicationCommunicator
        from .asgi import application

        sid = self.search()["id"]

        async def scenario():
            scope = {
                "type": "websocket",
                "path": "/events",
                "headers": [
                    (b"origin", b"http://localhost"),
                    (
                        b"cookie",
                        ("minprof=" + self.p.cookies["minprof"].value).encode(),
                    ),
                ],
            }
            c = ApplicationCommunicator(application, scope)
            await c.send_input({"type": "websocket.connect"})
            assert (await c.receive_output())["type"] == "websocket.accept"
            await c.send_input(
                {"type": "websocket.receive", "text": json.dumps({"id": sid})}
            )
            r = json.loads((await c.receive_output(timeout=5))["text"])
            assert r["items"][0]["name"] == "Awa K."
            await sync_to_async(api)(
                self.teacher, "me/presence/" + self.live, {}, method="delete"
            )
            next_r = json.loads((await c.receive_output(timeout=5))["text"])
            assert (
                next_r["version"] > r["version"]
                and next_r["items"][0]["name"] == "Jean M."
            )
            await c.send_input({"type": "websocket.disconnect", "code": 1000})
            await c.wait()

        async_to_sync(scenario)()

    def test_R16(self):
        b = self.reserve()
        for i, x in enumerate(["accept", "depart", "arrive"]):
            api(
                self.teacher,
                b + "/actions",
                dict(action=x, version=i + 1, arrivalConfirmed=True),
            )
        code = api(self.p, b + "/actions", dict(action="pin", version=4))["code"]
        api(self.teacher, b + "/actions", dict(action="start", version=4, code=code))
        u = Booking.objects.get().tutor
        call_command("suspend", str(u.pk))
        assert not Presence.objects.filter(tutor=u).exists()
        assert Ticket.objects.get().agent.roles == ["support"]
        assert Booking.objects.get().state == RUN
        api(self.teacher, "me", status=401)

    def test_reminders(self):
        from .tasks import cleanup

        start = (now() + mins(2880)).replace(hour=10)
        b = self.reserve(start=start.isoformat())
        api(
            self.teacher,
            b + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        assert Reminder.objects.count() == 4
        with patch("core.tasks.now", return_value=start - mins(55)):
            cleanup()
            cleanup()
        assert Event.objects.filter(action="Cours dans une heure").count() == 2

    def test_application(self):
        import base64

        c = Client()
        phone = "+2250100000009"
        for prefix in ["delayotp", "smsotp", "tryotp"]:
            cache.delete(prefix + digest(phone))
        code = api(c, "auth/challenges", {"phone": phone})["localCode"]
        api(c, "auth/verify", dict(phone=phone, code=code, role="teacher"))
        # Les vérificateurs de démonstration ne peuvent traiter qu’un dossier fictif.
        Account.objects.filter(phone=phone).update(fixture=True)
        api(
            c,
            "tutors/applications",
            dict(name="B. K.", bio="Professeur", language="Français"),
        )
        api(
            c,
            "me/calendar",
            dict(
                version=api(c, "me")["calendar_version"],
                calendar={str(i): [[0, 1440]] for i in range(7)},
            ),
            method="put",
        )
        api(
            c,
            "me/offers",
            dict(
                subject="Physique-chimie",
                area="Cocody",
                grade="3e",
                hourly=3000,
                travel=500,
                radius=2000,
                durations=[90],
            ),
            method="put",
        )
        assert len(self.search(start=(now() + mins(3600)).isoformat())["items"]) == 3
        reviewer = login(2, "verifier")
        u = Account.objects.get(phone=phone)
        path = "admin/applications/" + str(u.pk) + "/decision"
        decision = dict(
            approve=True, reason="Contrôlé", checked=True, version=u.version
        )
        api(reviewer, path, decision, 422)
        for kind in ["Identité", "Diplôme"]:
            api(
                c,
                "documents",
                dict(kind=kind, data=base64.b64encode(b"%PDF-fictif").decode()),
            )
        u.refresh_from_db()
        decision.update(version=u.version)
        api(reviewer, path, decision, 422)
        checks = {"profile": True}
        for doc in u.document_set.all():
            checks["identity" if doc.kind == "Identité" else "diploma"] = str(doc.pk)
            api(reviewer, "documents/" + str(doc.pk))
        decision.pop("checked")
        decision.update(checks=checks)
        api(reviewer, path, decision)
        assert len(self.search(start=(now() + mins(3600)).isoformat())["items"]) == 4
        api(reviewer, path, decision | dict(approve=False, version=u.version + 1))
        assert len(self.search(start=(now() + mins(3600)).isoformat())["items"]) == 3

    def test_counter_chat(self):
        b = self.reserve()
        api(
            self.teacher,
            b + "/actions",
            dict(action="counter", start=(now() + mins(51)).isoformat(), version=1),
        )
        api(
            self.p,
            b + "/actions",
            dict(action="accept", arrivalConfirmed=True, version=2),
        )
        api(self.p, b + "/messages", dict(version=3, text="Bonjour"))
        assert api(self.teacher, b + "/messages")[0]["text"] == "Bonjour"
        api(self.other, b + "/messages", status=404)
        api(
            self.p,
            b + "/actions",
            dict(action="block", reason="Signalement", version=4),
        )
        api(self.teacher, b + "/messages", dict(version=5, text="Bonjour"), 409)
        ticket = api(login(3, "support"), "admin/tickets")[0]
        assert "Bonjour" not in str(ticket)
