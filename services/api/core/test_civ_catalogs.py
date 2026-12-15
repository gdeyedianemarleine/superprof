"""Offline contracts for the two attributed gazetteers."""

import json
from collections import Counter
from pathlib import Path
from unittest import TestCase


class CatalogTests(TestCase):
    def load(self, name, license_name):
        data = json.loads(Path(__file__).with_name(name).read_text("utf-8"))
        self.assertEqual(data["license"], license_name)
        self.assertRegex(data["sha256"], r"^[a-f0-9]{64}$")
        self.assertTrue(data["licenseUrl"].startswith("https://"))
        self.assertTrue(data["source"])
        ids = set()
        for title, kind, area, lat, lon, identifier in data["items"]:
            self.assertTrue(title.strip() and kind and area)
            self.assertTrue(4 <= lat <= 11 and -9 <= lon <= -2)
            self.assertNotIn(identifier, ids)
            ids.add(identifier)
        return data["items"]

    def test_geonames(self):
        items = self.load("civ_places.json", "CC BY 4.0")
        self.assertGreater(len(items), 11000)
        self.assertTrue(all(row[5] > 0 for row in items))
        city = next(row for row in items if row[5] == 2288105)
        self.assertEqual(city[:3], ["Grand-Lahou", "ville", "Grands-Ponts"])
        self.assertAlmostEqual(city[3], 5.13825, places=3)
        self.assertAlmostEqual(city[4], -5.02123, places=3)
        self.assertGreater(Counter(row[0] for row in items)["Bouaké"], 1)

    def test_osm(self):
        items = self.load("civ_osm.json", "ODbL 1.0")
        self.assertGreater(len(items), 400)
        self.assertTrue(all(row[5] < 0 for row in items))
        self.assertEqual({row[1] for row in items}, {"quartier", "sous-quartier"})
        self.assertIn("Angré", {row[0] for row in items})
