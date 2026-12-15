"""Vérification sans fournisseur du lancement sur le domaine de production."""
import json
from pathlib import Path
import os
import runpy
import secrets
from django.test import Client

host = "superprof-apps.vercel.app"
# The API workflow sets test mode globally. Only this subprocess tests automatic launch.
os.environ.pop("MINPROF_ENV", None)
os.environ.update(
    VERCEL_ENV="production",
    VERCEL_PROJECT_PRODUCTION_URL=host,
    DJANGO_SECRET=secrets.token_urlsafe(64),
    MINPROF_DB_SCHEMA="minprof",
    DATABASE_URL="postgresql://owner:" + secrets.token_hex(16) + "@ep-ci.neon.tech/neondb",
    REDIS_URL="rediss://:" + secrets.token_hex(16) + "@redis.example.org",
    SMS_MODE="gateway",
    SMS_GATEWAY_URL="https://sms.example.org/messages",
    SMS_GATEWAY_USER="test",
    SMS_GATEWAY_PASSWORD=secrets.token_hex(16),
)
runpy.run_path("api/index.py")
from django.conf import settings
from django.urls import resolve

assert settings.PRODUCTION and not settings.DEBUG
assert settings.SESSION_COOKIE_SECURE
assert settings.ALLOWED_HOSTS == [host]
client = Client(HTTP_HOST=host, HTTP_X_FORWARDED_PROTO="https")
health = client.get("/api/health").json()
assert health["status"] == "configured" and health["registration"] == "open"
for endpoint in ("auth/challenges", "auth/verify", "me"):
    assert resolve("/api/v1/" + endpoint)
assert client.post("/api/v1/auth/demo").status_code == 404
assert client.get("/api/health", HTTP_HOST="other.vercel.app").status_code == 400

# Le contrat livré doit rester synchronisé avec les routes du serveur.
from core.urls import schema

published = json.loads((Path(__file__).resolve().parents[1] / "docs/openapi.json").read_bytes())
assert json.loads(schema(None).content) == published, "Régénérer docs/openapi.json"
