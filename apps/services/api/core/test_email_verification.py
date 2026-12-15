import os
import re
from unittest.mock import patch
from uuid import uuid4
from django.core.cache import cache
from django.test import Client, TestCase
from .common import digest, now, mins
from .models import Account, Session, Event, VerifiedEmail
from .tests import api


class EmailTests(TestCase):
    def setUp(self):
        self.owner = Account.objects.create(phone="+2250700000045", roles=["teacher"])
        self.client, self.session = self.connect(self.owner)
        self.target = f"{uuid4().hex}@example.test"
        env = patch.dict(
            os.environ,
            dict(
                MINPROF_SMTP_HOST="mailpit",
                MINPROF_SMTP_SECURITY="local",
                MINPROF_SMTP_PORT="1025",
                MINPROF_EMAIL_FROM="test@minprof.test",
                MINPROF_SMTP_USER="",
                MINPROF_SMTP_PASSWORD="",
                MINPROF_SMTP_EXTERNAL="false",
                SMS_MODE="simulation",
            ),
        )
        env.start()
        self.addCleanup(env.stop)
        backend = patch("core.email_verification.EmailBackend")
        self.smtp = backend.start()
        self.smtp.return_value.send_messages.return_value = 1
        self.addCleanup(backend.stop)

    def connect(self, owner):
        c = Client()
        c.cookies["minprof"] = token = uuid4().hex
        return c, Session.objects.create(
            owner=owner,
            digest=digest(token),
            role=owner.roles[0],
            expires=now() + mins(60),
        )

    def begin(self, status=200):
        return api(self.client, "me/email/challenge", dict(email=self.target), status)

    def challenge(self):
        response = self.begin()
        self.assertEqual(set(response), {"id", "expires"})
        message = self.smtp.return_value.send_messages.call_args.args[0][0]
        self.assertEqual(message.to, [self.target])
        code = re.search(r"\b[0-9]{6}\b", message.body).group()
        self.assertNotIn(self.target, cache.get(f"email:active:{self.owner.pk}"))
        return {"id": response["id"], "code": code}

    def test_private_single_use_and_delete(self):
        data = self.challenge()
        self.assertIsNone(api(self.client, "me/email")["email"])
        other, _ = self.connect(self.owner)
        api(other, "me/email/verify", data, 422)
        self.assertEqual(
            api(self.client, "me/email/verify", data)["email"], self.target
        )
        api(self.client, "me/email/verify", data, 422)
        self.assertNotIn(self.target, VerifiedEmail.objects.get().address)
        self.assertNotIn(self.target, str(list(Event.objects.values())))
        other, _ = self.connect(
            Account.objects.create(phone="+2250700000058", roles=["parent"])
        )
        self.assertIsNone(api(other, "me/email")["email"])
        self.assertIsNone(
            api(self.client, "me/email", {}, method="delete")["verified_at"]
        )
        self.assertFalse(VerifiedEmail.objects.exists())

    def test_expiration_cooldown_and_limits(self):
        data = self.challenge()
        self.begin(429)
        with patch("core.email_verification.now", return_value=now() + mins(5)):
            api(self.client, "me/email/verify", data, 422)
        for _ in range(5):
            api(self.client, "me/email/verify", dict(data, code="abcdef"), 422)
        api(self.client, "me/email/verify", data, 429)

    def test_replacement_and_pending_deletion(self):
        first = self.challenge()
        cache.delete(f"email:cooldown:{self.owner.pk}")
        second = self.challenge()
        api(self.client, "me/email/verify", first, 422)
        api(self.client, "me/email", {}, method="delete")
        api(self.client, "me/email/verify", second, 422)

    def test_fixture_invalid_address_and_delivery_failure(self):
        self.target = "x@example.test\nTo: x"
        self.begin(422)
        self.owner.fixture = True
        self.owner.save()
        self.begin(403)
        self.assertFalse(api(self.client, "me/email")["available"])
        self.smtp.assert_not_called()
        self.owner.fixture = False
        self.owner.save()
        self.target = f"{uuid4().hex}@example.test"
        self.smtp.return_value.send_messages.side_effect = OSError("secret")
        self.assertNotIn("secret", str(self.begin(503)))
        self.assertIsNone(cache.get(f"email:active:{self.owner.pk}"))

    def test_remote_requires_opt_in_gateway_and_verified_session(self):
        os.environ.update(
            MINPROF_SMTP_HOST="smtp.example.test",
            MINPROF_SMTP_SECURITY="starttls",
            MINPROF_SMTP_PORT="587",
        )
        self.begin(503)
        os.environ["MINPROF_SMTP_EXTERNAL"] = "true"
        self.begin(503)
        self.session.sms_verified = True
        self.session.save()
        self.begin(503)
        os.environ.update(
            SMS_MODE="gateway",
            SMS_GATEWAY_URL="https://gateway.example.test/messages",
            SMS_GATEWAY_USER="test",
            SMS_GATEWAY_PASSWORD=uuid4().hex,
        )
        os.environ["MINPROF_SMTP_SECURITY"] = "local"
        self.begin(503)
        self.smtp.assert_not_called()
        os.environ["MINPROF_SMTP_SECURITY"] = "starttls"
        self.challenge()
        self.assertTrue(self.smtp.call_args.kwargs["use_tls"])
        self.assertFalse(self.smtp.call_args.kwargs["use_ssl"])

    def test_implicit_tls(self):
        os.environ.update(MINPROF_SMTP_SECURITY="tls", MINPROF_SMTP_PORT="465")
        self.challenge()
        self.assertTrue(self.smtp.call_args.kwargs["use_ssl"])
        self.assertFalse(self.smtp.call_args.kwargs["use_tls"])
