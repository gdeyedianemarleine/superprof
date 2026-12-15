from unittest.mock import patch

from django.test import TransactionTestCase, Client
from .tests import api
from . import tests
from .models import Consent, Home, Presence
from .territories import select
from .gazetteer import nearest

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
