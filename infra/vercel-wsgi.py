"""Test hors réseau des deux racines Vercel avec les dépendances de livraison."""

import os
import runpy
import secrets
from django.test import Client

configured = os.getenv("MINPROF_ENV") == "production"
if configured:
    os.environ.update(
        DJANGO_SECRET=secrets.token_urlsafe(64),
        MINPROF_ALLOWED_HOSTS="minprof.example.org",
        DB_HOST="localhost",
        DB_NAME="minprof",
        DB_USER="minprof",
        DB_PASSWORD=secrets.token_urlsafe(),
        REDIS_URL="rediss://:" + secrets.token_urlsafe() + "@localhost",
        SMS_MODE="gateway",
        SMS_GATEWAY_URL="https://sms.example.org/messages",
        SMS_GATEWAY_USER="test",
        SMS_GATEWAY_PASSWORD=secrets.token_urlsafe(),
        MINPROF_OPEN="true",
        MINPROF_TRUST_PROXY="true",
    )

app = runpy.run_path("api/index.py")["app"]
from django.core.handlers.wsgi import WSGIHandler

assert isinstance(app, WSGIHandler)
client = Client(HTTP_HOST="minprof.example.org", HTTP_X_FORWARDED_PROTO="https")
assert client.get("/api/health").json()["status"] == (
    "configured" if configured else "configuration_required"
)
assert client.get("/api/index").status_code == 404
assert client.post("/api/v1/auth/demo").status_code == 404
if not configured:
    assert client.post("/api/v1/auth/verify").status_code == 503
else:
    from django.urls import resolve

    assert resolve("/api/v1/auth/verify")
    assert client.get("/api/health", HTTP_HOST="unknown.example.org").status_code == 400
