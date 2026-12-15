"""Recherche au domicile et rattachement d’une seule offre au devis."""

from django.test import TransactionTestCase, SimpleTestCase
from jsonschema import Draft4Validator

from . import tests
from .contract import schemas
from .models import Offer, Quote
from .tests import api


class SearchSchema(SimpleTestCase):
    def test_single_or_multiple(self):
        schema = Draft4Validator(schemas()["SearchFilters"])
        base = dict(home="id", grade="3e", duration=90, radius=5000, budget=10000)
        self.assertTrue(schema.is_valid(dict(base, subject="Français")))
        self.assertTrue(
            schema.is_valid(dict(base, subjects=["Français", "Mathématiques"]))
        )
        for bad in (
            {},
            dict(subjects=[]),
            dict(subjects=["A", "A"]),
            dict(subject="A", subjects=["A"]),
        ):
            self.assertFalse(schema.is_valid(base | bad))


class MultiSubject(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)
        self.filters["subjects"] = [self.filters.pop("subject"), "Mathématiques"]

    def test_coverage_before_distance_then_live_refresh(self):
        # The nearest tutor teaches mathematics at another level.
        maths = Offer.objects.filter(
            tutor__name="Awa K.", subject__title="Mathématiques"
        )
        maths.update(grade="4e")
        result = api(self.p, "searches", self.filters)
        rows = result["items"]
        self.assertEqual([row["name"] for row in rows], ["Jean M.", "Awa K."])
        self.assertEqual([len(row["matches"]) for row in rows], [2, 1])
        self.assertEqual(sum(zone["count"] for zone in result["zones"]), 2)
        for row in rows:
            self.assertFalse({"phone", "distance", "lat", "lon", "point"} & row.keys())
            for choice in row["matches"]:
                self.assertEqual(set(choice), {"id", "price", "subject"})
        maths.update(grade="3e")
        Offer.objects.filter(tutor__name="Jean M.").update(hourly=2000)
        fresh = api(self.p, "searches/" + result["id"])["items"]
        self.assertEqual([row["name"] for row in fresh], ["Awa K.", "Jean M."])
        self.assertEqual([len(row["matches"]) for row in fresh], [2, 2])
        # An unaffordable second offer cannot count towards coverage.
        cheaper = api(self.p, "searches", dict(self.filters, budget=5000))
        self.assertEqual(
            [row["name"] for row in cheaper["items"]], ["Jean M.", "Awa K."]
        )

    def test_secondary_offer_is_scoped_and_quoted_at_its_own_price(self):
        result = api(self.p, "searches", self.filters)
        sid = result["id"]
        row = result["items"][0]
        choice = row["matches"][1]
        self.assertEqual(choice["subject"], "Mathématiques")
        offer = choice["id"]
        for endpoint in ("profile", "slots"):
            url = f"searches/{sid}/{endpoint}?offer={offer}"
            api(self.other, url, status=404)
            data = api(self.p, url)
            self.assertEqual(data["offer"], offer)
        self.assertEqual(data["total"], choice["price"]["total"])
        other = Offer.objects.get(tutor_id=row["tutor"], subject__title="Français")
        api(self.p, "quotes", dict(search=sid, offer=str(other.pk)), 409)
        quote = api(self.p, "quotes", dict(search=sid, offer=offer))
        self.assertEqual(quote["price"], choice["price"])
        filters = Quote.objects.get(pk=quote["id"]).filters
        self.assertEqual(filters["subject"], "Mathématiques")
        self.assertNotIn("subjects", filters)
        child = api(self.p, "household/learners")[0]["id"]
        api(self.p, "bookings", dict(quote=quote["id"], child=child))
        self.assertEqual(api(self.p, "bookings")[0]["subject"], "Mathématiques")

    def test_only_one_discipline_available_at_this_grade(self):
        Offer.objects.filter(subject__title="Physique-chimie").update(grade="4e")
        rows = api(self.p, "searches", self.filters)["items"]
        self.assertEqual([row["subject"] for row in rows], ["Mathématiques"] * 2)
        self.assertTrue(all(len(row["matches"]) == 1 for row in rows))

    def test_input_and_alert(self):
        for subjects in (
            [],
            ["Français", " Français "],
            "Français",
            [None],
            ["Mathématiques", "Inconnue"],
            list(map(str, range(21))),
        ):
            api(self.p, "searches", dict(self.filters, subjects=subjects), 422)
        api(self.p, "searches", dict(self.filters, subject="Mathématiques"), 422)
        empty = api(self.p, "searches", dict(self.filters, budget=1))
        alert = api(self.p, "me/waitlist", dict(search=empty["id"]))
        self.assertEqual(alert["subjects"], self.filters["subjects"])
