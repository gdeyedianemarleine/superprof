import secrets

from django.test import SimpleTestCase
from .vercel_launch import HOST, launch


class VercelLaunch(SimpleTestCase):
    def test_canonical_deployment_only(self):
        env = dict(
            VERCEL_ENV="production",
            VERCEL_PROJECT_PRODUCTION_URL=HOST,
            MINPROF_DB_SCHEMA="minprof",
            DATABASE_URL="postgresql://owner:" + secrets.token_hex(16) + "@ep-ci.neon.tech/neondb",
            REDIS_URL="rediss://:" + secrets.token_hex(16) + "@redis.example.org",
            SMS_MODE="gateway",
            SMS_GATEWAY_URL="https://sms.example.org/messages",
            SMS_GATEWAY_USER="user",
            SMS_GATEWAY_PASSWORD=secrets.token_hex(16),
        )
        self.assertEqual(launch(env), "signing_required")
        env["DJANGO_SECRET"] = secrets.token_urlsafe(64)
        self.assertEqual(launch(dict(env, VERCEL_ENV="preview", MINPROF_ENV="production")), "closed")
        self.assertEqual(launch(dict(env, VERCEL_PROJECT_PRODUCTION_URL="other.vercel.app")), "manual")
        self.assertEqual(launch(dict(env, SMS_MODE="simulation")), "configuration_required")
        closed = dict(env, MINPROF_OPEN="false")
        self.assertEqual(launch(closed), "production")
        self.assertEqual(closed["MINPROF_OPEN"], "false")
        self.assertEqual(launch(env), "production")
        self.assertEqual(env["MINPROF_OPEN"], "true")
        self.assertEqual(env["MINPROF_ALLOWED_HOSTS"], HOST)
