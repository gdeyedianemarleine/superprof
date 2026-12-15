from django.test import TransactionTestCase

from . import tests
from .models import Home
from .zones import centers


class HomeLocations(TransactionTestCase):
    path = "me/home-locations"

    def setUp(self):
        tests.Pilot.setUp(self)
        self.address = tests.api(self.p, "addresses")[0]
        self.payload = dict(home=self.address["id"], favorite=True, version=0)

    def test_private_addresses_and_public_sector_centers(self):
        tests.api(self.teacher, self.path, status=403)
        tests.api(self.other, self.path, self.payload, 404)
        result = tests.api(self.p, self.path)
        self.assertEqual(
            result["items"], [dict(self.address, favorite=False, version=0)]
        )
        self.assertEqual(
            {r["area"]: (r["lon"], r["lat"]) for r in result["zones"]},
            centers(True),
        )
        self.assertNotIn("instructions", str(result))

    def test_persistent_choice_and_stale_updates(self):
        tests.api(self.p, self.path, self.payload | {"favorite": 1}, 422)
        tests.api(self.p, self.path, self.payload | {"home": "absent"}, 422)
        self.assertTrue(
            tests.api(self.p, self.path, self.payload)["items"][0]["favorite"]
        )
        tests.api(self.p, self.path, self.payload, 409)
        self.assertTrue(tests.api(self.p, self.path)["items"][0]["favorite"])
        update = self.payload | {"version": 1, "favorite": False}
        self.assertFalse(tests.api(self.p, self.path, update)["items"][0]["favorite"])
        Home.objects.filter(pk=self.address["id"]).update(archived=True)
        tests.api(self.p, self.path, self.payload, 404)
        self.assertEqual(tests.api(self.p, self.path)["items"], [])
