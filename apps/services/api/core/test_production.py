"""Contrôles hors ligne du profil de déploiement."""

import os
import secrets
import subprocess
import sys
from pathlib import Path

from django.core.exceptions import ImproperlyConfigured
from django.test import SimpleTestCase

from .production import configure


class ProductionTest(SimpleTestCase):
    def setUp(self):
        self.params = dict(
            MINPROF_ENV="production",
            MINPROF_HSTS_PRELOAD="true",
            DJANGO_SECRET=secrets.token_urlsafe(60),
            MINPROF_ALLOWED_HOSTS="app.example.org,api.example.org",
            DB_HOST="db",
            DB_NAME="minprof",
            DB_USER="service",
            DB_PASSWORD=secrets.token_urlsafe(20),
            REDIS_URL="rediss://:"
            + secrets.token_urlsafe(20)
            + "@redis.example.org:6379/0",
            SMS_MODE="gateway",
            SMS_GATEWAY_URL="https://sms.example.org/v1/messages",
            SMS_GATEWAY_USER="sms",
            SMS_GATEWAY_PASSWORD=secrets.token_urlsafe(20),
        )

    def test_deployment(self):
        hosts, db, redis = configure(self.params)
        self.assertEqual(hosts, ["app.example.org", "api.example.org"])
        self.assertEqual(db["OPTIONS"]["sslmode"], "verify-full")
        self.assertTrue(redis.endswith(":6379"))
        env = {
            k: os.environ[k]
            for k in ("PATH", "HOME", "LD_LIBRARY_PATH")
            if k in os.environ
        }
        result = subprocess.run(
            [
                sys.executable,
                "manage.py",
                "check",
                "--deploy",
                "--fail-level",
                "WARNING",
            ],
            env=env | self.params,
            cwd=Path(__file__).resolve().parents[1],
            capture_output=True,
            text=True,
            timeout=45,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        # Traverser la pile réelle de middleware sans contacter de fournisseur.
        check = """
from django.test import Client
from django.conf import settings
client = Client(HTTP_HOST="api.example.org")
assert settings.PRODUCTION and not settings.TESTING and settings.EXTERNAL
assert client.get("/openapi.json").status_code == 301
assert client.get("/openapi.json", secure=True, HTTP_HOST="outside.example.org").status_code == 400
response = client.get("/openapi.json", secure=True)
assert response.status_code == 200
assert response["X-Frame-Options"] == "DENY"
assert "max-age=" in response["Strict-Transport-Security"]
assert "/api/v1/auth/demo" not in response.json()["paths"]
assert client.post("/api/v1/auth/demo", secure=True).status_code == 404
"""
        result = subprocess.run(
            [sys.executable, "manage.py", "shell", "-c", check],
            env=env | self.params,
            cwd=Path(__file__).resolve().parents[1],
            capture_output=True,
            text=True,
            timeout=45,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_neon(self):
        env = {k: v for k, v in self.params.items() if not k.startswith("DB_")}
        secret = secrets.token_hex(16)
        url = f"postgresql://owner:{secret}%40@ep-test-pooler.eu.neon.tech/neondb?sslmode=require&channel_binding=require"
        _, db, _ = configure(env | {"DATABASE_URL": url})
        self.assertEqual(db["NAME"], "neondb")
        self.assertEqual(db["PASSWORD"], secret + "@")
        self.assertTrue(db["DISABLE_SERVER_SIDE_CURSORS"])
        _, isolated, _ = configure(
            env | {"DATABASE_URL": url, "MINPROF_DB_SCHEMA": "minprof"}
        )
        self.assertFalse(isolated["DISABLE_SERVER_SIDE_CURSORS"])
        self.assertEqual(isolated["HOST"], "ep-test.eu.neon.tech")
        self.assertEqual(
            isolated["OPTIONS"]["options"], "-c search_path=minprof,public"
        )
        with self.assertRaises(ImproperlyConfigured):
            configure(env | {"DATABASE_URL": url, "MINPROF_DB_SCHEMA": "unknown"})
        self.assertEqual(db["OPTIONS"]["sslmode"], "verify-full")
        self.assertEqual(
            db["OPTIONS"]["sslrootcert"], os.environ.get("SSL_CERT_FILE") or "system"
        )
        _, direct, _ = configure(env | {"DATABASE_URL": url.replace("-pooler", "")})
        self.assertFalse(direct["DISABLE_SERVER_SIDE_CURSORS"])
        for bad in (
            url + "&host=localhost",
            url.replace("require", "disable"),
            url.replace(".tech", ".tech.example.org"),
            url.replace("/neondb", ":bad/neondb"),
        ):
            with self.assertRaises(ImproperlyConfigured) as err:
                configure(env | {"DATABASE_URL": bad})
            self.assertNotIn(secret, str(err.exception))
        with self.assertRaises(ImproperlyConfigured):
            configure(self.params | {"DATABASE_URL": url})

    def test_brevo_credentials(self):
        from .production import smtp_credentials

        env = dict(
            self.params,
            MINPROF_SMTP_EXTERNAL="true",
            MINPROF_SMTP_HOST="smtp-relay.brevo.com",
            MINPROF_EMAIL_FROM=" sender@example.org\n",
            MINPROF_SMTP_USER=" login ",
            MINPROF_SMTP_PASSWORD=" key\n",
        )
        configure(env)
        self.assertEqual(smtp_credentials(env), ("login", "key"))
        with self.assertRaises(ImproperlyConfigured):
            configure(dict(env, MINPROF_SMTP_PASSWORD=" "))
        env["MINPROF_SMTP_HOST"] = "mail.example.org"
        self.assertEqual(smtp_credentials(env)[1], " key\n")

    def test_missing_rejected(self):
        for name in self.params.keys() - {"MINPROF_ENV", "MINPROF_HSTS_PRELOAD"}:
            with self.subTest(name=name), self.assertRaises(
                ImproperlyConfigured
            ) as exc:
                configure(self.params | {name: ""})
            self.assertNotIn(self.params["DJANGO_SECRET"], str(exc.exception))

    def test_insecure_rejected(self):
        for invalid in [
            {"DJANGO_SECRET": "x" * 55},
            {"MINPROF_ALLOWED_HOSTS": "*"},
            {"MINPROF_ALLOWED_HOSTS": "app.example.org, .example.org"},
            {"MINPROF_TRUST_PROXY": "yes"},
            {"DB_HOST": "db.example.org", "DB_SSLMODE": "disable"},
            {"DB_PASSWORD": "local"},
            {"REDIS_URL": "redis://redis:6379"},
            {"REDIS_URL": "redis://:nottobeprintedhere@redis.example.org"},
            {"REDIS_URL": self.params["REDIS_URL"] + "?ssl_cert_reqs=none"},
            {"SMS_MODE": "simulation"},
            {"SMS_GATEWAY_URL": "http://sms.example.org/messages"},
            {"SMS_GATEWAY_URL": "https://sms.example.org/messages?key=private"},
            {"MINPROF_SMTP_HOST": "mailpit", "MINPROF_SMTP_SECURITY": "local"},
            {"MINPROF_SMTP_EXTERNAL": "true"},
            {"JEKO_ENABLED": "1"},
        ]:
            with self.subTest(field=next(iter(invalid))), self.assertRaises(
                ImproperlyConfigured
            ):
                configure(self.params | invalid)

    def test_private_compose(self):
        hosts, db, redis = configure(
            self.params
            | {
                "DB_SSLMODE": "disable",
                "REDIS_URL": "redis://:" + secrets.token_urlsafe(20) + "@redis:6379",
            }
        )
        self.assertEqual(db["OPTIONS"]["sslmode"], "disable")
        self.assertTrue(redis.endswith("@redis:6379"))
