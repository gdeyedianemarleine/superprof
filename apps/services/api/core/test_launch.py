from io import StringIO
from unittest.mock import patch
from django.core.management import call_command
from django.core.management.base import CommandError
from django.test import TestCase, override_settings
from .tests import api, login
from .models import Account, Session
from .common import Failure
from . import sms
from .management.commands.check_launch import clean_database


class Launch(TestCase):
    def test_clean_import(self):
        out = StringIO()
        call_command("import_subjects", stdout=out)
        self.assertFalse(Account.objects.exists())
        call_command("check_launch", database_only=True, stdout=out)
        call_command("demo")
        with self.assertRaises(CommandError):
            call_command("check_launch", database_only=True, stdout=out)
        self.assertFalse(clean_database())

    def test_no_old_session_or_seed(self):
        call_command("demo")
        client = login(0, "parent")
        with override_settings(TESTING=False, EXTERNAL=True):
            api(client, "me", status=401)
            with self.assertRaises(Failure):
                call_command("demo")
            Account.objects.filter(fixture=True).update(fixture=False)
            api(client, "me", status=401)
            Session.objects.update(sms_verified=True)
            api(client, "me")
            api(
                client,
                "addresses",
                dict(
                    label="Lieu", area="Cocody", confirmed=True, landmark="cocody-place"
                ),
                422,
            )

    @override_settings(TESTING=False, EXTERNAL=True)
    def test_no_simulated_sms_or_accounts(self):
        for env in ({}, {"SMS_MODE": "simulation"}):
            with patch.dict("os.environ", env, clear=True):
                self.assertFalse(sms.gateway_configured())
                with self.assertRaises(Failure):
                    sms.simulated()
        self.assertFalse(Account.objects.exists())
        self.assertNotIn(
            "/api/v1/auth/demo", self.client.get("/openapi.json").json()["paths"]
        )
