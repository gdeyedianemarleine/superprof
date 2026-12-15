import json
from asgiref.sync import async_to_sync
from asgiref.testing import ApplicationCommunicator
from django.test import TransactionTestCase
from django.core.management import call_command
from .asgi import application
from .tests import api, login, tick
from .geo import Search, Offer, candidates, mins, now, snapshot


class GeoStream(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        tick(True)
        self.parent = login(0, "parent")
        self.data = dict(
            home=api(self.parent, "addresses")[0]["id"],
            subject="Physique-chimie",
            grade="3e",
            duration=90,
            radius=5000,
            budget=10000,
        )
        self.sid = api(self.parent, "searches", self.data)["id"]
        self.s = Search.objects.select_related("home", "session__owner").get(
            pk=self.sid
        )

    def test_price_half_up_and_page_after_calendar(self):
        Offer.objects.filter(tutor__name="Awa K.").update(hourly=3001)
        t = now()

        def page(budget):
            return candidates(
                self.s.session.owner,
                self.s.home,
                self.data | dict(budget=budget),
                t + mins(45),
                t,
                page_size=1,
            )

        with self.assertNumQueries(1):
            self.assertEqual(page(5002)[0]["price"]["total"], 5002)
        self.assertEqual(page(5001), [])

    def test_snapshot_does_not_extend_inactive_search(self):
        expiry = self.s.expires
        data = snapshot(self.s, renew=False)
        self.s.refresh_from_db()
        self.assertEqual(expiry, self.s.expires)
        self.assertEqual(len(data["items"]), 2)
        self.assertTrue(
            all(
                not set(item).intersection({"lat", "lon", "point", "distance"})
                for item in data["items"]
            )
        )

    def test_stream_denies_other_session(self):
        outsider = login(0, "parent")
        cookie = ("minprof=" + outsider.cookies["minprof"].value).encode()

        async def run():
            connection = ApplicationCommunicator(
                application,
                {
                    "type": "websocket",
                    "path": "/events",
                    "headers": [(b"origin", b"http://localhost"), (b"cookie", cookie)],
                },
            )
            await connection.send_input({"type": "websocket.connect"})
            await connection.receive_output()
            await connection.send_input(
                {"type": "websocket.receive", "text": json.dumps({"id": self.sid})}
            )
            response = await connection.receive_output(timeout=5)
            self.assertEqual(response["type"], "websocket.close")
            self.assertEqual(response["code"], 4403)
            await connection.send_input({"type": "websocket.disconnect", "code": 1000})
            await connection.wait()

        async_to_sync(run)()
