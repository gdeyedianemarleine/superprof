import json
from asgiref.testing import ApplicationCommunicator
from channels.db import database_sync_to_async
from django.test import TransactionTestCase
from django.core.management import call_command
from django.db import transaction
from .asgi import application
from .common import audit, Session
from .tests import api, login


class InboxTest(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.client = login(0, "parent")
        self.sid = api(self.client, "me")["session_id"]
        self.owner = Session.objects.get(pk=self.sid).owner

    async def connect(self, sid, native=False):
        cookie = ("minprof=" + self.client.cookies["minprof"].value).encode()
        ws = ApplicationCommunicator(
            application,
            {
                "type": "websocket",
                "path": "/events",
                "headers": (
                    []
                    if native
                    else [(b"origin", b"http://localhost"), (b"cookie", cookie)]
                ),
            },
        )
        await ws.send_input({"type": "websocket.connect"})
        await ws.receive_output()
        await ws.send_input(
            {
                "type": "websocket.receive",
                "text": json.dumps(
                    {
                        "id": "alerts:" + sid,
                        "token": self.client.cookies["minprof"].value if native else "",
                    }
                ),
            }
        )
        return ws

    async def disconnect(self, ws):
        await ws.send_input({"type": "websocket.disconnect", "code": 1000})
        await ws.wait()

    async def test_native_token(self):
        ws = await self.connect(self.sid, native=True)
        self.assertEqual(
            json.loads((await ws.receive_output(timeout=5))["text"]), {"refresh": True}
        )
        await self.disconnect(ws)

    async def test_session_mismatch(self):
        ws = await self.connect(str(self.owner.pk))
        self.assertEqual((await ws.receive_output(timeout=5))["code"], 4403)
        await self.disconnect(ws)

    async def test_invalidation_only_after_commit_and_revocation(self):
        ws = await self.connect(self.sid)

        async def hint():
            self.assertEqual(
                json.loads((await ws.receive_output(timeout=5))["text"]),
                {"refresh": True},
            )

        await hint()

        @database_sync_to_async
        def emit(rollback=False):
            with transaction.atomic():
                audit(None, "Avis", self.owner, self.owner)
                transaction.set_rollback(rollback)

        await emit(True)
        self.assertTrue(await ws.receive_nothing(timeout=0.15))
        await emit()
        await hint()
        await database_sync_to_async(Session.objects.filter(pk=self.sid).delete)()
        await emit()
        self.assertEqual((await ws.receive_output(timeout=5))["code"], 4403)
        await self.disconnect(ws)
