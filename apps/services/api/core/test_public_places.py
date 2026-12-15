from django.test import TransactionTestCase
from . import tests
from .models import Home
from .public_places import places


class PublicPlacesTests(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)

    def test_public_places_never_confirmed(self):
        options = tests.api(self.p, "me")["public_places"]
        self.assertEqual(len(options), 3)
        self.assertEqual(tests.api(self.teacher, "me")["public_places"], [])
        for option in options:
            self.assertEqual(set(option), {"id", "label", "source"})
            d = dict(
                label=option["label"], near=option["id"], area="Cocody", confirmed=False
            )
            raw = tests.api(self.p, "addresses", d)
            home = Home.objects.get(pk=raw["id"])
            self.assertFalse(home.confirmed)
            self.assertAlmostEqual(home.point.x, places()[option["id"]]["lon"])
            self.assertAlmostEqual(home.point.y, places()[option["id"]]["lat"])
            search = tests.api(self.p, "searches", dict(self.filters, home=raw["id"]))
            self.assertTrue(search["items"])
            tests.api(
                self.p,
                "quotes",
                dict(search=search["id"], offer=search["items"][0]["id"]),
                422,
            )

    def test_refuse_wrong_area_and_mixed_input(self):
        base = dict(label="Quartier", near="chu-cocody", area="Cocody", confirmed=False)
        for change in [
            dict(confirmed=True),
            dict(near="inconnu"),
            dict(area="Angré"),
            dict(lon=-3.99, lat=5.35),
            dict(landmark="cocody-place"),
        ]:
            tests.api(self.p, "addresses", base | change, 422)
