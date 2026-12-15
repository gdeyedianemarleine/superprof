from django.test import TransactionTestCase
from . import tests
from .tests import api
from .zones import centers
from .models import Event


class Zones(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.data = dict(place=2288105, district="Exemple", sector="Nord")

    def test_locality_to_lesson(self):
        z = api(self.admin, "admin/zones", self.data)
        area = z["label"]
        self.assertEqual(area, "Grand-Lahou · Exemple · Nord")
        self.assertIn(area, api(self.p, "me")["areas"])
        self.assertNotIn(area, centers(False))
        self.assertEqual(api(self.admin, "admin/zones"), [z])
        addr = dict(
            label="Lieu",
            area=area,
            confirmed=True,
            lat=5.13825,
            lon=-5.02123,
            instructions="Entrée",
        )
        api(self.p, "addresses", addr)
        api(self.p, "addresses", addr | dict(lat=5.35, lon=-3.99), 422)
        offer = dict(
            area=area,
            subject="Français",
            grade="3e",
            hourly=3000,
            travel=0,
            radius=5000,
            durations=[60],
        )
        api(self.teacher, "me/offers/preview", offer)
        path = "admin/zones/" + z["id"]
        api(self.p, path, dict(active=False, version=1), 403)
        api(self.admin, path, dict(active=False, version=1))
        api(self.admin, path, dict(active=True, version=1), 409)
        api(self.teacher, "me/offers/preview", offer, 422)
        api(self.p, "addresses", addr, 422)
        self.assertNotIn(area, api(self.p, "me")["areas"])
        api(self.admin, path, dict(active=True, version=2))
        self.assertIn(area, api(self.p, "me")["areas"])
        self.assertEqual(Event.objects.filter(resource=z["id"]).count(), 3)

    def test_admin_and_integrity(self):
        api(self.p, "admin/zones", status=403)
        api(self.teacher, "admin/zones", self.data, 403)
        for bad in (
            dict(place=True),
            dict(place=0),
            dict(district=""),
            dict(sector="Tel 0700000000"),
            dict(lon=3),
        ):
            api(self.admin, "admin/zones", self.data | bad, 422)
        api(self.admin, "admin/zones", self.data)
        api(self.admin, "admin/zones", self.data | dict(sector="Nôrd"), 409)

    def test_distinguish_homonyms(self):
        places = api(self.admin, "locations?q=kofikro")["items"]
        ids = [row["id"] for row in places if row["name"] == "Kofikro"][:2]
        zones = [
            api(self.admin, "admin/zones", dict(place=i, district="", sector=""))
            for i in ids
        ]
        self.assertEqual(len({z["label"] for z in zones}), 2)
