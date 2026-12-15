from datetime import timedelta
from django.test import TransactionTestCase

from . import tests
from .tests import api
from .common import now
from .gazetteer import catalog


class CampaignTests(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.city = next(p["id"] for p in catalog()[0].values() if p["kind"] == "ville")
        self.fields = dict(
            category="newsletter",
            title="Lecture",
            body="Atelier de lecture",
            audience="parent",
            city=self.city,
            start=None,
            end=(now() + timedelta(days=1)).isoformat(),
        )
        self.pref = dict(
            city=self.city, newsletter=True, announcement=False, version=None
        )

    def test_targeting_consent_and_metrics(self):
        identifier = api(self.admin, "admin/campaigns", self.fields)["id"]
        route = "campaigns/" + identifier
        self.assertEqual(api(self.p, "campaigns")["items"], [])
        api(self.p, route, dict(action="open"), 404)
        self.assertEqual(api(self.teacher, "campaigns", self.pref)["items"], [])
        self.assertEqual(
            api(self.other, "campaigns", self.pref | {"city": None})["items"], []
        )
        result = api(self.p, "campaigns", self.pref)
        self.assertEqual(result["items"][0]["id"], identifier)
        self.assertNotIn("body", result["items"][0])
        for _ in range(2):
            self.assertEqual(
                api(self.p, route, dict(action="open"))["body"], self.fields["body"]
            )
        self.assertEqual(api(self.admin, "admin/campaigns")["items"][0]["opened"], 1)
        api(self.p, "consents", dict(purpose="marketing", granted=False))
        api(self.p, route, dict(action="open"), 404)
        version = result["preferences"]["version"]
        api(self.p, "campaigns", self.pref | {"version": version}, 409)
        self.assertEqual(api(self.p, "campaigns")["items"], [])
        api(self.p, "campaigns", self.pref | {"newsletter": False})
        self.assertFalse(api(self.p, "consents")[-1]["granted"])

    def test_withdrawal_forgets_city_and_topics(self):
        api(self.p, "campaigns", self.pref)
        api(self.p, "consents", dict(purpose="marketing", granted=False))
        api(self.p, "consents", dict(purpose="marketing", granted=True))
        fresh = api(self.p, "campaigns")["preferences"]
        self.assertIsNone(fresh["city"])
        self.assertFalse(fresh["newsletter"])
        self.assertFalse(fresh["announcement"])

    def test_scheduling_permissions_and_removal(self):
        api(self.teacher, "admin/campaigns", self.fields, 403)
        api(self.p, "admin/campaigns", status=403)
        api(self.p, "campaigns", self.pref | {"newsletter": 1}, 422)
        for invalid in (
            dict(city=0),
            dict(audience="admin"),
            dict(body="abc@example.org"),
            dict(start=self.fields["end"]),
            dict(category="sms"),
        ):
            api(self.admin, "admin/campaigns", self.fields | invalid, 422)
        for change in (
            dict(start=(now() + timedelta(hours=1)).isoformat()),
            dict(end=None),
            dict(category="announcement"),
        ):
            api(self.admin, "admin/campaigns", self.fields | change)
        self.assertEqual(api(self.p, "campaigns", self.pref)["items"], [])
        identifier = api(self.admin, "admin/campaigns", self.fields)["id"]
        path = "admin/campaigns/" + identifier
        api(self.p, path, dict(action="cancel"), 403)
        api(self.admin, path, dict(action="cancel"))
        api(self.admin, path, dict(action="cancel"), 409)
        self.assertEqual(api(self.p, "campaigns")["items"], [])
