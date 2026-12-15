import asyncio
import os
from contextlib import suppress
from uuid import UUID

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "core.settings")
from django.core.asgi import get_asgi_application

http = get_asgi_application()
from channels.routing import ProtocolTypeRouter, URLRouter
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.security.websocket import AllowedHostsOriginValidator
from channels.db import database_sync_to_async
from channels.sessions import CookieMiddleware
from django.urls import path
from django.db import transaction
from .geo import Failure, Search, digest, limit, now, one, snapshot
from .monitoring import stream_failure
from .models import Session
from .common import require
from . import sms
from django.conf import settings


class Stream(AsyncJsonWebsocketConsumer):
    task = None
    inbox = None
    session = None
    auth_timeout = 10
    max_lifetime = 480

    async def connect(self):
        await self.accept()
        self.timeout = asyncio.create_task(self.wait_for_auth())

    async def wait_for_auth(self):
        await asyncio.sleep(self.auth_timeout)
        await self.close(code=4408)

    async def receive_json(self, content):
        if self.task:
            return
        self.timeout.cancel()
        try:
            token = self.scope.get("cookies", {}).get("minprof") or content.get(
                "token", ""
            )
            if not token or not isinstance(token, str) or len(token) > 256:
                raise ValueError()
            self.token = digest(token)
            target = content["id"]
            if not isinstance(target, str):
                raise ValueError()
            if target.startswith("alerts:"):
                self.session = UUID(target[7:])
            else:
                self.search = UUID(target)
        except (KeyError, TypeError, ValueError, AttributeError):
            await self.close(code=4403)
            return
        self.task = asyncio.create_task(self.stream())

    @database_sync_to_async
    def refresh(self, initial):
        with transaction.atomic():
            s = one(
                Search.objects.select_related(
                    "home", "session__owner"
                ).select_for_update(of=("self",)),
                pk=self.search,
                session__digest=self.token,
                session__role="parent",
                session__owner__roles__contains=["parent"],
                session__owner__active=True,
                session__expires__gt=now(),
            )
            require(
                settings.TESTING
                or (s.session.sms_verified and not s.session.owner.fixture),
                "Session expirée.",
                401,
            )
            if initial:
                limit("streams" + str(s.session.owner_id), 30, 60)
            # Only explicit HTTP activity renews the private search.
            return snapshot(s, renew=False), 15 if s.filters.get("start") else 3

    @database_sync_to_async
    def authorize_inbox(self, initial):
        session = one(
            Session.objects.select_related("owner"),
            pk=self.session,
            digest=self.token,
            expires__gt=now(),
            owner__active=True,
        )
        owner = session.owner
        require(
            settings.TESTING or (session.sms_verified and not owner.fixture),
            "Session expirée.",
            401,
        )
        require(
            session.role in owner.roles and not (settings.EXTERNAL and owner.fixture)
        )
        if session.role in ("admin", "support", "verifier") and not owner.fixture:
            require(
                session.sms_verified
                and sms.gateway_configured()
                and set(owner.roles) <= {"admin", "support", "verifier"}
            )
        if initial:
            limit("inbox-streams" + str(owner.pk), 30, 60)
        return f"inbox.{owner.pk}"

    async def inbox_changed(self, event):
        if self.inbox is None:
            return
        try:
            if await self.authorize_inbox(False) == self.inbox:
                await self.send_json({"refresh": True})
        except Failure:
            await self.close(code=4403)

    async def watch_inbox(self):
        self.inbox = await self.authorize_inbox(True)
        await self.channel_layer.group_add(self.inbox, self.channel_name)
        # Resync after subscription to cover disconnects and dropped signals.
        await self.send_json({"refresh": True})
        while True:
            await asyncio.sleep(25)
            await self.authorize_inbox(False)
            await self.send_json({"heartbeat": True})

    async def stream(self):
        try:
            async with asyncio.timeout(self.max_lifetime):
                if self.session:
                    return await self.watch_inbox()
                initial = True
                while True:
                    result, delay = await self.refresh(initial)
                    initial = False
                    await self.send_json(result)
                    await asyncio.sleep(delay)
        except TimeoutError:
            await self.close(code=4410)
        except Failure as e:
            await self.close(code=4429 if e.status == 429 else 4403)
        except Exception:
            await database_sync_to_async(stream_failure)()
            await self.close(code=1011)

    async def disconnect(self, code):
        for job in (self.timeout, self.task):
            if job:
                job.cancel()
                with suppress(asyncio.CancelledError):
                    await job
        if self.inbox:
            await self.channel_layer.group_discard(self.inbox, self.channel_name)


routes = URLRouter([path("events", Stream.as_asgi())])
browser = AllowedHostsOriginValidator(CookieMiddleware(routes))


async def websocket(scope, receive, send):
    # Native Flutter sockets omit Origin. Never accept ambient cookies there.
    if any(name.lower() in (b"origin", b"cookie") for name, _ in scope["headers"]):
        return await browser(scope, receive, send)
    await routes(dict(scope, cookies={}), receive, send)


application = ProtocolTypeRouter({"http": http, "websocket": websocket})
