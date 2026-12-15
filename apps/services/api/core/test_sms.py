"""Aucun accès au réseau ni envoi SMS. La connexion HTTPS est remplacée."""

import json
import os
import re
from unittest.mock import patch

from django.test import TestCase, override_settings

from . import sms
from .models import Account, Session
from .tests import api

CONFIG = dict(
    SMS_MODE="gateway",
    SMS_GATEWAY_URL="https://sms.example.invalid/3rdparty/v1/messages",
    SMS_GATEWAY_USER="test",
    SMS_GATEWAY_PASSWORD="test-secret",
)


@override_settings(
    CACHES={
        "default": {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "test-minprof-sms",
        }
    }
)
class SmsTests(TestCase):
    phone = "+2250100000011"
    target = "+2250500000022"

    def setUp(self):
        sms.cache.clear()
        env = patch.dict(os.environ, CONFIG)
        env.start()
        self.addCleanup(env.stop)
        transport = patch("core.sms.HTTPSConnection", autospec=True)
        self.connection = transport.start()
        self.addCleanup(transport.stop)
        self.gateway = self.connection.return_value
        self.response = self.gateway.getresponse.return_value
        self.response.status = 202
        self.response.read.return_value = b'{"id":"test-receipt","state":"Pending"}'

    def payload(self, n=-1):
        call = self.gateway.request.call_args_list[n]
        self.assertEqual(call.args, ("POST", "/3rdparty/v1/messages"))
        self.assertTrue(call.kwargs["headers"]["Authorization"].startswith("Basic "))
        return json.loads(call.kwargs["body"])

    def code(self, n=-1):
        return re.search(r"Code ([0-9]{6}) ", self.payload(n)["textMessage"]["text"])[1]

    def verify(self, code, status=200):
        return api(
            self.client,
            "auth/verify",
            dict(phone=self.phone, role="parent", code=code),
            status,
        )

    def login(self):
        self.assertTrue(sms.gateway_configured())
        result = api(self.client, "auth/challenges", dict(phone=self.phone))
        self.assertEqual(result, {"delivery": "sms"})
        self.assertEqual(self.payload()["phoneNumbers"], [self.phone])
        self.assertEqual(self.payload()["ttl"], 300)
        self.verify(self.code())
        self.assertTrue(Session.objects.get().sms_verified)

    def test_auth_privacy_and_replay(self):
        self.login()
        self.verify(self.code(), 422)
        Account.objects.create(phone="+2250100000033", roles=["support"])
        for kind in ("export", "fermeture"):
            result = api(self.client, "me/privacy/challenge", dict(kind=kind))
            self.assertEqual(result, {"delivery": "sms"})
            self.assertEqual(self.payload()["phoneNumbers"], [self.phone])
            api(self.client, "me/privacy", dict(kind=kind, code=self.code()))
            api(self.client, "me/privacy", dict(kind=kind, code=self.code()), 422)

    def test_double_proof_and_notice(self):
        self.login()
        result = api(self.client, "me/phone/challenge", dict(phone=self.target))
        self.assertEqual(set(result), {"id", "delivery", "expires"})
        self.assertEqual(self.payload(-2)["phoneNumbers"], [self.phone])
        self.assertEqual(self.payload()["phoneNumbers"], [self.target])
        data = dict(id=result["id"], oldCode=self.code(-2), newCode=self.code())
        with self.captureOnCommitCallbacks(execute=True):
            result = api(self.client, "me/phone", data)
            self.assertFalse(result["simulatedNotice"])
            self.assertFalse(Session.objects.get().sms_verified)
        self.assertEqual(self.payload()["phoneNumbers"], [self.phone])
        self.assertNotIn("Code", self.payload()["textMessage"]["text"])
        self.assertEqual(Account.objects.get().phone, self.target)

    def test_simulation_cannot_verify_sms(self):
        with patch.dict(os.environ, SMS_MODE="simulation"):
            self.assertFalse(sms.gateway_configured())
            challenge = api(self.client, "auth/challenges", dict(phone=self.phone))
        self.verify(challenge["localCode"], 422)
        self.connection.assert_not_called()

    def test_fixture_and_invalid_config(self):
        Account.objects.create(phone=self.phone, fixture=True)
        api(self.client, "auth/challenges", dict(phone=self.phone), 503)
        with patch.dict(os.environ, SMS_GATEWAY_URL="http://sms.invalid/messages"):
            self.assertFalse(sms.gateway_configured())
            api(self.client, "auth/challenges", dict(phone=self.target), 503)
        self.connection.assert_not_called()

    def test_gateway_error_no_fallback(self):
        self.response.status = 302
        result = api(self.client, "auth/challenges", dict(phone=self.phone), 503)
        self.assertEqual(result["message"], sms.UNAVAILABLE)
        self.assertNotIn("localCode", result)
        self.verify(self.code(), 422)
        self.gateway.request.side_effect = TimeoutError("test-secret")
        result = api(self.client, "auth/challenges", dict(phone=self.target), 503)
        self.assertNotIn("test-secret", str(result))
