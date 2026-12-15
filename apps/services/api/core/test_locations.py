from unittest.mock import patch

from django.test import TransactionTestCase, Client, SimpleTestCase
from .tests import api
from . import tests
from .models import Consent, Home, Presence
from .territories import select
from .gazetteer import nearest
from .boundaries import build_grid, resolve, UNKNOWN

CODE = "ci2288105"
GPS = {"lat": 5.138251, "lon": -5.021231, "consent": True}


class NationalDirectory(TransactionTestCase):
    setUp = tests.Pilot.setUp

    def test_search_and_activate(self):
        items = api(self.p, "locations?q=Gr%C3%A2nd%20Lahou")["items"]
        place = next(i for i in items if i["id"] == 2288105)
        self.assertEqual(place["name"], "Grand-Lahou")
        city = select(CODE, "minprof_ci2288105_demo")
        self.assertEqual(city.name, "Grand-Lahou")
        self.assertEqual(city.centers[city.name], (place["lon"], place["lat"]))
        for code, database in [
            (CODE, "minprof"),
            (CODE, "minprof_ci22881056_demo"),
            ("abidjan", "minprof_ci2288105_demo"),
            ("ci0001", "minprof_ci0001_demo"),
            ("ci1", "minprof_ci1_demo"),
        ]:
            with self.assertRaises(RuntimeError):
                select(code, database)
        api(self.p, "locations?q=--", status=422)
        api(Client(), "locations?q=grand", status=401)
        self.assertLessEqual(len(api(self.teacher, "locations?q=ko")["items"]), 25)

    def test_no_tracking(self):
        before = [model.objects.count() for model in (Consent, Home, Presence)]
        result = api(self.p, "locations/reverse", GPS)
        self.assertEqual(result["name"], "Grand-Lahou")
        self.assertEqual(result["boundary"], "Lahou-Kpanda")
        self.assertEqual(result["boundary_id"], 19619176)
        self.assertTrue(result["boundary_uncertain"])
        self.assertEqual(resolve(5.2, -5), ("Grand-Lahou", 19619172, True))
        self.assertNotEqual(result["lat"], GPS["lat"])
        self.assertEqual(result["distance_m"], 0)
        self.assertEqual(
            [model.objects.count() for model in (Consent, Home, Presence)], before
        )
        api(self.p, "locations/reverse", GPS | {"consent": False}, 403)
        api(self.p, "locations/reverse", GPS | {"lat": True}, 422)
        api(self.p, "locations/reverse", GPS | {"lon": -184}, 422)
        api(self.p, "locations/reverse", GPS | {"lat": 45}, 404)
        api(self.p, "locations/reverse", GPS | {"name": "privé"}, 422)
        with patch("core.common.cache.incr", return_value=91):
            api(self.p, "locations/reverse", GPS, 429)

    def test_grid_across_edge(self):
        places = {
            1: dict(lat=5.19999, lon=-5, name="Repère", kind="quartier"),
            2: dict(lat=5.22, lon=-5, name="Centre", kind="ville"),
        }
        with patch(
            "core.gazetteer.catalog",
            return_value=(places, {(25, -25): [1], (26, -25): [2]}, []),
        ):
            nearest_place = nearest(5.20001, -5)
        self.assertEqual(nearest_place["name"], "Repère")
        self.assertEqual(nearest_place["nearby_city"], "Centre")

    def test_osm_lookup(self):
        items = api(self.p, "locations?q=angre")["items"]
        place = next(i for i in items if i["id"] < 0 and i["name"] == "Angré")
        code = f"cio{-place['id']}"
        city = select(code, f"minprof_{code}_demo")
        self.assertEqual(city.name, place["name"])
        response = api(
            self.teacher,
            "locations/reverse",
            dict(lat=place["lat"], lon=place["lon"], consent=True),
        )
        self.assertEqual(response["name"], place["name"])
        self.assertEqual(response["distance_m"], 0)
        self.assertEqual(response["boundary"], "Cocody")
        self.assertFalse(response["boundary_uncertain"])


class Boundaries(SimpleTestCase):
    outer = [[-5, 5], [-4, 5], [-4, 6], [-5, 6], [-5, 5]]
    inner = [[-4.7, 5.3], [-4.7, 5.7], [-4.3, 5.7], [-4.3, 5.3], [-4.7, 5.3]]

    def test_boundary_holes_and_rounding(self):
        other = [[1, 1], [1, 2], [2, 2], [2, 1], [1, 1]]
        geometry = dict(
            type="MultiPolygon", coordinates=[[self.outer, self.inner], [other]]
        )
        with patch(
            "core.boundaries.index",
            return_value=build_grid([["A", 1, geometry, False]]),
        ):
            self.assertEqual(resolve(5.2, -4.9), ("A", 1, False))
            self.assertEqual(resolve(1.5, 1.5), ("A", 1, False))
            self.assertEqual(resolve(5.5, -4.5), UNKNOWN)
            self.assertEqual(resolve(5.3, -4.5), UNKNOWN)
            self.assertEqual(resolve(5.99, -4.9999), UNKNOWN)
            self.assertEqual(resolve(5, -5), UNKNOWN)
            self.assertEqual(resolve(0, 0), UNKNOWN)

    def test_boundary_uncertain_and_overlap(self):
        area = dict(type="Polygon", coordinates=[self.outer])
        for items in [
            [["A", 1, area, True]],
            [["A", 1, area, False], ["B", 2, area, False]],
        ]:
            with patch("core.boundaries.index", return_value=build_grid(items)):
                self.assertEqual(
                    resolve(5.2, -4.9), ("A", 1, True) if len(items) == 1 else UNKNOWN
                )
