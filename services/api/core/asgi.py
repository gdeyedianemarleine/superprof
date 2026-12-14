import os, asyncio

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "core.settings")
from django.core.asgi import get_asgi_application

http = get_asgi_application()
from channels.routing import ProtocolTypeRouter, URLRouter
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.security.websocket import AllowedHostsOriginValidator
from channels.db import database_sync_to_async
from django.urls import path
from .urls import *


class Stream(AsyncJsonWebsocketConsumer):
    task = None

    async def receive_json(self, content):
        if self.task:
            return
        self.token = digest(
            self.scope.get("cookies", {}).get("minprof") or content.get("token", "")
        )
        self.search = content["id"]
        self.task = asyncio.create_task(self.stream())

    @database_sync_to_async
    def refresh(self):
        with transaction.atomic():
            s = one(
                Search.objects.select_for_update(),
                pk=self.search,
                session__digest=self.token,
                session__role="parent",
                session__owner__active=True,
                session__expires__gt=now(),
            )
            return snapshot(s)

    async def stream(self):
        try:
            while True:
                await self.send_json(await self.refresh())
                await asyncio.sleep(3)
        except Exception:
            await self.close(code=4403)

    async def disconnect(self, code):
        if self.task:
            self.task.cancel()


from channels.sessions import CookieMiddleware

application = ProtocolTypeRouter(
    {
        "http": http,
        "websocket": AllowedHostsOriginValidator(
            CookieMiddleware(URLRouter([path("events", Stream.as_asgi())]))
        ),
    }
)
