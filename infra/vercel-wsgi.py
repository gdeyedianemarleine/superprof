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

if not configured:
    from unittest.mock import patch
    from core import neon_health
    import psycopg

    assert client.get("/api/health").json()["database"] == "configuration_required"
    with patch.dict(
        os.environ,
        {
            "DATABASE_URL": "postgresql://owner:"
            + secrets.token_hex(16)
            + "@ep-ci-pooler.eu.neon.tech/neondb",
            "MINPROF_DB_SCHEMA": "minprof",
        },
    ), patch.object(psycopg, "connect") as connect:
        conn = connect.return_value.__enter__.return_value
        cur = conn.cursor.return_value.__enter__.return_value
        cur.fetchone.return_value = (True,)
        assert neon_health.check() == "ready"
        assert conn.read_only is True
        assert connect.call_args.kwargs["host"] == "ep-ci.eu.neon.tech"
        cur.fetchone.return_value = (False,)
        assert neon_health.check() == "incomplete"
        connect.side_effect = psycopg.OperationalError("private")
        assert neon_health.check() == "unavailable"

if not configured:
    from core.service_health import check
    from core.production import cache_config
    from redis.exceptions import RedisError

    assert check({}) == {
        "sms": "configuration_required",
        "redis": "configuration_required",
    }
    gateway = dict(
        SMS_MODE="gateway",
        SMS_GATEWAY_URL="https://sms.example.org/messages",
        SMS_GATEWAY_USER="test",
        SMS_GATEWAY_PASSWORD=secrets.token_hex(16),
    )
    url = "rediss://:" + secrets.token_hex(16) + "@redis.example.org:6379"
    with patch("core.service_health.Redis.from_url") as connect:
        assert (
            check(dict(gateway, REDIS_URL=url + "?ssl_cert_reqs=none"))["redis"]
            == "invalid_url"
        )
        assert (
            check(dict(REDIS_URL=url, MINPROF_REDIS_SINGLE_DB="wrong"))["redis"]
            == "invalid_mode"
        )
        assert check(dict(REDIS_URL=url + "\nOTHER=value"))["redis"] == "invalid_url"
        connect.assert_not_called()
        assert check(dict(gateway, REDIS_URL=url)) == {
            "sms": "configured",
            "redis": "reachable",
        }
        assert [c.args[0] for c in connect.call_args_list] == [url + "/0", url + "/1"]
        connect.reset_mock()
        assert (
            check(
                dict(REDIS_URL=f'REDIS_URL="{url}"\n', MINPROF_REDIS_SINGLE_DB="true")
            )["redis"]
            == "reachable"
        )
        assert connect.call_count == 1
        connect.side_effect = RedisError("private")
        assert check(dict(REDIS_URL=url))["redis"] == "unavailable"
    cfg = cache_config(url, "abidjan", True)
    assert (
        cfg["LOCATION"] == url + "/0" and cfg["KEY_PREFIX"] == "minprof:abidjan:cache"
    )
    assert cache_config(url, "abidjan", False)["LOCATION"] == url + "/1"
