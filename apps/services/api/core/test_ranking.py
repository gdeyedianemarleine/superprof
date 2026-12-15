from django.test import TransactionTestCase

from . import tests
from .models import Account, Offer
from .tests import api


class SearchRanking(TransactionTestCase):
    setUp = tests.Pilot.setUp
    search = tests.Pilot.search

    def test_masked_name_only_and_private_alert(self):
        Account.objects.filter(name="Awa K.").update(name="Awa Konan")
        self.assertEqual(self.search(publicName="aWa")["items"][0]["name"], "Awa K.")
        snapshot = self.search(publicName="Konan", minRating=4)
        self.assertEqual(self.search(publicName="Konan")["items"], [])
        self.assertNotIn("Konan", str(snapshot))
        api(self.p, "me/waitlist", {"search": snapshot["id"]})
        alert = api(self.p, "me/waitlist")["items"][0]
        self.assertEqual(alert["minRating"], 4)
        self.assertEqual(alert["publicName"], "Konan")
        self.assertEqual(api(self.other, "me/waitlist")["items"], [])

    def test_price_and_relevance(self):
        Offer.objects.filter(tutor__name="Jean M.").update(hourly=2000)
        for order, first in [
            ("subjects", "Awa K."),
            ("near", "Awa K."),
            ("price_asc", "Jean M."),
            ("price_desc", "Awa K."),
        ]:
            self.assertEqual(self.search(sort=order)["items"][0]["name"], first)
        rows = self.search(sort="relevance", weights=[0, 0, 0, 0, 100])["items"]
        self.assertEqual([row["score"] for row in rows], [65, 50])
        self.assertIsNone(rows[0]["rating"])
        self.assertNotIn("distance", rows[0])
        self.assertEqual(self.search(minRating=1)["items"], [])
        self.assertEqual(len(self.search(sort="rating")["items"]), 2)
        self.assertEqual(len(self.search(sort="fresh")["items"]), 2)

    def test_reject_invalid_preferences(self):
        for request in [
            dict(publicName="0700000000"),
            dict(minRating=True),
            dict(minRating=6),
            dict(sort="arbitrary"),
            dict(sort="relevance", weights=[1, 2, 3, 4, 5]),
            dict(sort="relevance", weights=[101, -1, 0, 0, 0]),
            dict(sort="near", start="2026-11-01T10:00:00Z"),
        ]:
            api(self.p, "searches", self.filters | request, status=422)
