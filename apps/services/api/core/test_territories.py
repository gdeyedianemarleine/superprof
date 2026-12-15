from django.conf import settings
from django.test import TransactionTestCase
from .territories import select
from . import tests
from .tests import api
from .models import Home
from .tasks import app


class CityBoundary(TransactionTestCase):
    setUp = tests.Pilot.setUp

    def test_instance(self):
        city = settings.CITY
        profile = api(self.p, "me")
        self.assertEqual(profile["city"], city.name)
        self.assertEqual(profile["areas"], list(city.centers))
        self.assertEqual(set(Home.objects.values_list("area", flat=True)), {city.first})
        self.assertEqual(len(api(self.p, "searches", self.filters)["items"]), 2)
        wrong = "Cocody" if city.name == "Bouaké" else "Bouaké Centre"
        api(self.p, "addresses", dict(label="Lieu", area=wrong), 422)
        api(
            self.teacher,
            "me/offers/preview",
            dict(
                area=wrong,
                subject="Français",
                grade="3e",
                hourly=3000,
                travel=0,
                radius=5000,
                durations=[60],
            ),
            422,
        )
        if city.name == "Bouaké":
            self.assertEqual(profile["public_places"], [])
            self.assertEqual(app.conf.task_default_queue, "minprof-bouake")
            self.assertEqual(settings.CACHES["default"]["KEY_PREFIX"], "minprof:bouake")
            api(
                self.p,
                "addresses",
                dict(
                    label="Lieu",
                    area=city.first,
                    confirmed=True,
                    lat=5.35,
                    lon=-3.99,
                    instructions="Portail",
                ),
                422,
            )

    def test_invalid_config(self):
        for code, db in [
            ("bouake", "minprof"),
            ("abidjan", "minprof_bouake_demo"),
            ("elsewhere", "minprof"),
        ]:
            with self.assertRaises(RuntimeError):
                select(code, db)
