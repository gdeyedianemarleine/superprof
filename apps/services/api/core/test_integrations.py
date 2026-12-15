from io import StringIO
from unittest.mock import patch
import os
from django.core.management import call_command
from django.core.management.base import CommandError
from django.test import SimpleTestCase


class ConfigurationChecks(SimpleTestCase):
    def test_payment_policy_diagnostics_hide_invalid_values(self):
        self.enterContext(patch("core.jeko.configured", return_value=True))
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.enterContext(patch.dict(os.environ, {"JEKO_ENABLED": "1"}, clear=True))
        for value, expected in (("wave,orange", "wave, orange"), ("", "suspendues")):
            os.environ["JEKO_PAYMENT_METHODS"] = value
            out = StringIO()
            call_command("check_integrations", stdout=out)
            self.assertIn(expected, out.getvalue())
        os.environ["JEKO_PAYMENT_METHODS"] = "wave,exemple-prive"
        out = StringIO()
        with self.assertRaises(CommandError) as failure:
            call_command("check_integrations", stdout=out)
        self.assertIn("JEKO_PAYMENT_METHODS invalide", out.getvalue())
        self.assertNotIn("exemple-prive", str(failure.exception) + out.getvalue())

    def test_default_compose(self):
        out = StringIO()
        with patch.dict(
            os.environ,
            {"MINPROF_SMTP_HOST": "mailpit", "MINPROF_SMTP_SECURITY": "local"},
            clear=True,
        ):
            call_command("check_integrations", stdout=out)
        self.assertIn("capture locale", out.getvalue())
        self.assertIn("simulation", out.getvalue())
        self.assertIn("Jèko · désactivé", out.getvalue())

    def test_incomplete_configuration_is_private(self):
        out = StringIO()
        with patch.dict(
            os.environ,
            {
                "JEKO_ENABLED": "1",
                "JEKO_API_KEY": "exemple-prive",
                "SMS_MODE": "gateway",
                "MINPROF_SMTP_HOST": "smtp.example.org",
            },
            clear=True,
        ):
            with self.assertRaises(CommandError) as failure:
                call_command("check_integrations", stdout=out)
        self.assertNotIn("exemple-prive", str(failure.exception) + out.getvalue())
        self.assertIn("SMS, SMTP, Jèko", str(failure.exception))
