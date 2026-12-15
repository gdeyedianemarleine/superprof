from django.core.management import call_command
from django.test import Client, TestCase

from .models import Session
from .tests import api, login


class MobileStaff(TestCase):
    def setUp(self):
        call_command("demo")
        self.mobile = Client(HTTP_X_MOBILE="1")

    def test_no_mobile_staff_tokens(self):
        for i, role in [(2, "verifier"), (3, "support"), (7, "admin")]:
            api(self.mobile, "auth/demo", dict(role=role, account=i), 403)
            api(self.mobile, "auth/verify", dict(role=role), 403)
        self.assertFalse(Session.objects.exists())
        for i, role in [(0, "parent"), (1, "teacher")]:
            self.assertIn(
                "token", api(self.mobile, "auth/demo", dict(role=role, account=i))
            )

    def test_existing_sessions(self):
        client = login(7, "admin")
        self.assertEqual(api(client, "me")["role"], "admin")
        client.defaults["HTTP_X_MOBILE"] = "1"
        api(client, "me", status=403)
        api(client, "auth/logout", {})
        client = login(0, "parent")
        client.defaults["HTTP_X_MOBILE"] = "1"
        api(client, "auth/role", dict(role="admin"), 403)
        self.assertEqual(api(client, "me")["role"], "parent")
