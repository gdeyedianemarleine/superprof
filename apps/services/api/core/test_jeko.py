"""Aucun appel marchand. Connexion TLS remplacée avant toute exécution."""

import json
import os
from unittest import TestCase
from unittest.mock import patch
from uuid import uuid4

from . import jeko


class Jeko(TestCase):
    def setUp(self):
        self.id = str(uuid4())
        self.store = str(uuid4())
        self.args = ("MINPROF-TEST", 5000, "wave")
        self.env = dict(
            JEKO_ENABLED="1",
            JEKO_API_KEY="fake-key",
            JEKO_API_KEY_ID="fake-id",
            JEKO_STORE_ID=self.store,
            JEKO_SUCCESS_URL="https://example.org/success",
            JEKO_ERROR_URL="https://example.org/error",
        )
        self.enterContext(patch.dict(os.environ, self.env))
        os.environ.pop("JEKO_PAYMENT_METHODS", None)
        self.tls = self.enterContext(patch("core.jeko.HTTPSConnection"))
        self.conn = self.tls.return_value
        self.response = self.conn.getresponse.return_value
        self.response.status = 200
        self.response.getheader.return_value = "300"
        self.data = dict(
            id=self.id,
            storeId=self.store,
            type="redirect",
            reference=self.args[0],
            paymentMethod="wave",
            status="pending",
        )
        self.url = "https://pay.jeko.africa/pay_request/pr/" + self.id

    def respond(self, **params):
        self.response.read.return_value = json.dumps(self.data | params).encode()

    def read(self):
        return jeko.retrieve(self.id, *self.args)

    def test_allowed_methods_are_explicit_and_checked_before_creation_only(self):
        self.assertEqual(jeko.payment_methods(), jeko.METHODS)
        os.environ["JEKO_PAYMENT_METHODS"] = " mtn, orange "
        self.assertEqual(jeko.payment_methods(), ("mtn", "orange"))
        self.assertRaises(jeko.JekoError, jeko.create, *self.args)
        for invalid in (
            "", "  ", "wave,", "wave,card", "wave,wave", "Wave", "wave,,mtn"
        ):
            with self.subTest(value=invalid):
                os.environ["JEKO_PAYMENT_METHODS"] = invalid
                self.assertEqual(jeko.payment_methods(), ())
                self.assertRaises(jeko.JekoError, jeko.create, *self.args)
        self.tls.assert_not_called()
        self.assertTrue(jeko.configured())
        self.respond()
        self.assertEqual(self.read()["status"], "pending")
        self.assertEqual(self.conn.request.call_args.args[0], "GET")

    def test_create(self):
        self.respond(redirectUrl=self.url)
        self.assertTrue(jeko.configured())
        self.assertEqual(jeko.create(*self.args)["redirectUrl"], self.url)
        self.tls.assert_called_once_with("api.jeko.africa", timeout=8)
        method, path, raw, headers = self.conn.request.call_args.args
        self.assertEqual((method, path), ("POST", "/partner_api/payment_requests"))
        self.assertEqual(headers["X-API-KEY"], "fake-key")
        self.assertEqual(headers["X-API-KEY-ID"], "fake-id")
        self.assertEqual(
            json.loads(raw),
            dict(
                storeId=self.store,
                amountCents=500000,
                currency="XOF",
                reference=self.args[0],
                paymentDetails=dict(
                    type="redirect",
                    data=dict(
                        paymentMethod="wave",
                        successUrl=self.env["JEKO_SUCCESS_URL"],
                        errorUrl=self.env["JEKO_ERROR_URL"],
                    ),
                ),
            ),
        )

    def test_mobile_money_methods_match_the_confirmed_choice(self):
        for method in ("wave", "orange", "mtn", "moov", "djamo", "jeko"):
            with self.subTest(method=method):
                self.respond(paymentMethod=method, redirectUrl=self.url)
                jeko.create(self.args[0], 5000, method)
                payload = json.loads(self.conn.request.call_args.args[2])
                self.assertEqual(payload["paymentDetails"]["data"]["paymentMethod"], method)
                self.assertEqual(payload["amountCents"], 500000)
                self.respond(paymentMethod="wave" if method != "wave" else "mtn")
                self.assertRaises(jeko.JekoError, jeko.retrieve, self.id, self.args[0], 5000, method)

    def test_disabled_or_unsafe_configuration(self):
        for key, value in (
            ("JEKO_ENABLED", ""),
            ("JEKO_STORE_ID", "x"),
            ("JEKO_API_KEY", "secret\r\n"),
            ("JEKO_API_KEY_ID", ""),
            ("JEKO_SUCCESS_URL", "http://example.org"),
            ("JEKO_ERROR_URL", "https://user@example.org/x"),
        ):
            with patch.dict(os.environ, {key: value}):
                self.assertFalse(jeko.configured())
                self.assertRaises(jeko.JekoError, jeko.create, *self.args)
        self.tls.assert_not_called()

    def test_invalid_inputs(self):
        for value in (False, True, 0, -1, "10", 1.2, 2**53):
            self.assertRaises(jeko.JekoError, jeko.create, self.args[0], value, "wave")
        self.assertRaises(jeko.JekoError, jeko.create, "bad", 100, "wave")
        self.assertRaises(jeko.JekoError, jeko.create, self.args[0], 100, "bank")
        for value in (None, "../stores", self.id + "?foo=bar"):
            self.assertRaises(jeko.JekoError, jeko.retrieve, value, *self.args)
        self.tls.assert_not_called()

    def test_redirect_and_identity(self):
        for url in (
            "",
            self.url + "?target=x",
            self.url.replace("africa", "africa.evil.org"),
            self.url.replace(self.id, str(uuid4())),
            self.url.replace("https", "http"),
        ):
            self.respond(redirectUrl=url)
            self.assertRaises(jeko.JekoError, jeko.create, *self.args)
        for key, value in (
            ("status", "paid"),
            ("id", str(uuid4())),
            ("storeId", str(uuid4())),
            ("reference", "OTHER"),
            ("type", "soundbox"),
            ("paymentMethod", "orange"),
        ):
            self.respond(**{key: value})
            self.assertRaises(jeko.JekoError, self.read)

    def test_status(self):
        for status in ("pending", "error"):
            self.respond(status=status)
            self.assertEqual(
                self.read(),
                dict(status=status, redirectUrl="", id=self.id, retry_after=300),
            )
            self.assertEqual(
                self.conn.request.call_args.args,
                ("GET", "/partner_api/payment_requests/" + self.id),
            )
        tx = dict(status="success", amount=dict(amount=500000, currency="XOF"))
        self.respond(status="success", transaction=tx)
        self.assertEqual(self.read()["status"], "success")
        for value in (
            None,
            {},
            tx | {"status": "pending"},
            tx | {"amount": dict(amount=500000, currency="EUR")},
            tx | {"amount": dict(amount=5000, currency="XOF")},
            tx | {"amount": dict(amount=500000.0, currency="XOF")},
        ):
            self.respond(status="success", transaction=value)
            self.assertRaises(jeko.JekoError, self.read)

    def test_opaque_errors_no_retries(self):
        for status, body in (
            (302, b""),
            (429, b""),
            (200, b"fake-key"),
            (200, b"[]"),
            (200, b" " * 65537),
        ):
            self.response.status = status
            self.response.read.return_value = body
            self.assertRaises(jeko.JekoError, self.read)
        self.conn.request.side_effect = TimeoutError("fake-key")
        with self.assertRaises(jeko.JekoError) as exc:
            jeko.create(*self.args)
        self.assertNotIn("fake-key", str(exc.exception))
        self.assertEqual(self.conn.request.call_count, 6)
        self.assertEqual(self.conn.close.call_count, 6)
