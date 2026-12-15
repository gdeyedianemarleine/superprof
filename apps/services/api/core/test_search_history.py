from unittest.mock import patch

from django.test import TransactionTestCase
from redis.exceptions import RedisError

from . import tests
from .tests import api, login


class PrivateHistory(TransactionTestCase):
    setUp = tests.Pilot.setUp
    search = tests.Pilot.search
    path = "me/search-history"

    def test_private_history_omits_home_name_and_results(self):
        self.search(publicName="Awa", sort="price_asc")
        self.search(publicName="Jean", sort="price_asc")
        rows = api(self.p, self.path)["items"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["criteria"]["sort"], "price_asc")
        for data in ["Awa", "Jean", self.filters["home"], "publicName", "tutor"]:
            self.assertNotIn(data, str(rows))
        for client in (self.other, login(0, "parent")):
            self.assertEqual(api(client, self.path)["items"], [])
        api(self.teacher, self.path, status=403)
        api(self.teacher, self.path, {}, method="delete", status=403)

    def test_paging_and_erasure(self):
        for i in range(6):
            self.search(budget=5000 + i)
        data = api(self.p, self.path)
        self.assertEqual(len(data["items"]), 5)
        self.assertEqual(data["items"][0]["criteria"]["budget"], 5005)
        page = self.path + "?before=" + data["next"]
        self.assertEqual(api(self.p, page)["items"][0]["criteria"]["budget"], 5000)
        api(self.other, page, status=409)
        api(self.p, self.path, {}, method="delete")
        self.assertEqual(api(self.p, self.path), {"items": [], "next": None})
        api(self.p, page, status=409)

    def test_optional_cache(self):
        with patch("core.search_history._rows", side_effect=RedisError()):
            self.assertTrue(self.search()["items"])
            api(self.p, self.path, status=503)
