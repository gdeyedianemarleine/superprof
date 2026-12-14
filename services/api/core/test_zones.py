from django.contrib.gis.geos import Point
from django.test import SimpleTestCase, TransactionTestCase

from . import tests
from .common import mins, now
from .geo import BANDS, group_zones
from .models import Account, Offer, Presence


class Zones(SimpleTestCase):
    def test_partition_preserves_order_and_never_splits_off_a_singleton(self):
        for bands, expected in [
            ([0, 1, 2, 2, 3, 4], ["near", "middle", "far"]),
            ([0, 1, 2, 3], ["near", "outer"]),
            ([1, 2, 3, 3], ["inner", "far"]),
            ([1, 2, 3], ["sector"]),
            ([0, 1, 2], ["sector"]),
            ([], []),
        ]:
            with self.subTest(bands=bands):
                items = [{"band": BANDS[b], "id": i} for i, b in enumerate(bands)]
                zones = group_zones(items, "Angré")
                self.assertEqual([z["id"] for z in zones], expected)
                self.assertEqual([i["id"] for i in items], list(range(len(items))))
                self.assertEqual(sum(z["count"] for z in zones), len(items))
                for zone in zones:
                    self.assertEqual(set(zone), {"id", "label", "count"})
                    self.assertGreaterEqual(zone["count"], 2)
                    self.assertEqual(
                        zone["count"], sum(i["zone"] == zone["id"] for i in items)
                    )


class SearchFilters(TransactionTestCase):
    setUp = tests.Pilot.setUp
    search = tests.Pilot.search

    def test_language_radius_total_and_refresh(self):
        Account.objects.filter(name="Jean M.").update(language="Dioula")
        jean = Presence.objects.filter(tutor__name="Jean M.")
        jean.update(point=Point(-3.99, 5.38, srid=4326))
        for filters in [
            dict(language="Dioula", radius=2000),
            dict(language="Dioula", budget=5749),
            dict(language="Anglais"),
            dict(budget=4999),
        ]:
            with self.subTest(filters=filters):
                empty = self.search(**filters)
                self.assertEqual(empty["zones"], [])
                self.assertEqual(empty["items"], [])
        snapshot = self.search(radius=5000, language="dioula", budget=5750)
        self.assertEqual([i["name"] for i in snapshot["items"]], ["Jean M."])
        self.assertEqual(snapshot["items"][0]["zone"], "sector")
        self.assertEqual(
            snapshot["zones"], [dict(id="sector", label="Secteur de Cocody", count=1)]
        )
        Offer.objects.filter(tutor__name="Jean M.").update(radius=2000)
        refreshed = tests.api(self.p, "searches/" + snapshot["id"])
        self.assertEqual(refreshed["zones"], [])
        self.assertEqual(refreshed["items"], [])

    def test_planned_search_exposes_only_sector_even_without_presence(self):
        Presence.objects.all().delete()
        snapshot = self.search(start=(now() + mins(2880)).isoformat())
        self.assertEqual(
            snapshot["zones"],
            [
                dict(
                    id="sector", label="Secteur de Cocody", count=len(snapshot["items"])
                )
            ],
        )
        self.assertGreaterEqual(len(snapshot["items"]), 2)
        for item in snapshot["items"]:
            self.assertEqual(item["zone"], "sector")
            self.assertTrue(
                {"band", "distance", "point", "lat", "lng"}.isdisjoint(item)
            )
