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


class Stream(AsyncJsonWebsocketConsumer):
    task = None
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
            self.search = UUID(content["id"])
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
            if initial:
                limit("streams" + str(s.session.owner_id), 30, 60)
            # Only explicit HTTP activity renews the private search.
            return snapshot(s, renew=False), 15 if s.filters.get("start") else 3

    async def stream(self):
        try:
            async with asyncio.timeout(self.max_lifetime):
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


application = ProtocolTypeRouter(
    {
        "http": http,
        "websocket": AllowedHostsOriginValidator(
            CookieMiddleware(URLRouter([path("events", Stream.as_asgi())]))
        ),
    }
)
