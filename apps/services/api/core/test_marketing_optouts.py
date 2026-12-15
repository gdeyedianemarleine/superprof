from unittest.mock import patch
from django.test import TransactionTestCase

from . import tests
from .campaign_models import CampaignPreference
from .marketing_optouts import ADMIN, REQUEST, DONE
from .models import Account, Event, Session
from .tests import api, login


class MarketingOptouts(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = login(7, "admin")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.subscribe = dict(
            newsletter=True, announcement=True, city=None, version=None
        )
        self.choice = api(self.p, "campaigns", self.subscribe)["preferences"]
        self.request = dict(version=self.choice["version"])

    def test_assisted_withdrawal_and_check(self):
        stats = api(self.admin, ADMIN)
        self.assertEqual(
            (stats["subscribed"], stats["announcement"], stats["newsletter"]), (1, 1, 1)
        )
        api(self.other, REQUEST, self.request, 409)
        api(self.p, REQUEST, self.request)
        self.assertFalse(api(self.p, "campaigns")["preferences"]["granted"])
        stats = api(self.admin, ADMIN)
        self.assertEqual((stats["pending"], stats["subscribed"]), (1, 0))
        row = stats["items"][0]
        self.assertEqual(set(row), {"id", "created"})
        check = dict(request=row["id"])
        api(self.teacher, ADMIN, check, 403)
        api(self.admin, ADMIN, check | dict(enabled=True), 422)
        api(self.admin, ADMIN, check)
        self.assertFalse(CampaignPreference.objects.exists())
        self.assertEqual(api(self.admin, ADMIN)["pending"], 0)
        api(self.admin, ADMIN, check, 404)
        self.assertEqual(Event.objects.filter(action=DONE).count(), 1)

    def test_new_consent_wins_and_mobile_denied(self):
        api(self.p, ADMIN, status=403)
        api(self.admin, ADMIN, dict(request=self.choice["version"]), 404)
        api(self.p, REQUEST, self.request)
        check = dict(request=api(self.admin, ADMIN)["items"][0]["id"])
        version = api(self.p, "campaigns")["preferences"]["version"]
        api(self.p, "campaigns", self.subscribe | dict(version=version))
        api(self.admin, ADMIN, check, 404)
        self.assertTrue(api(self.p, "campaigns")["preferences"]["granted"])
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        api(self.admin, ADMIN, status=403)
