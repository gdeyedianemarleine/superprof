from unittest.mock import patch
from django.test import TransactionTestCase
from django.db import IntegrityError
from . import tests
from .models import Offer
from .price_history import PriceRevision


class PriceHistoryTests(TransactionTestCase):
    setUp = tests.Pilot.setUp
    path = "me/price-history"

    def save(self, status=200, **changes):
        return tests.api(
            self.teacher,
            "me/offers",
            dict(
                subject="Physique-chimie",
                grade="4e",
                area="Angré",
                hourly=3001,
                travel=500,
                radius=2000,
                durations=[90, 60],
                version=1,
            )
            | changes,
            status,
            method="put",
        )

    def test_R050_lifecycle_and_privacy(self):
        offer = self.save()["id"]
        self.save(version=2, hourly=4500)
        self.save(409, version=2)
        self.save(version=3, active=False)
        self.save(version=4, active=True)
        rows = tests.api(self.teacher, self.path + "?q=Angr")["items"]
        self.assertEqual(
            [r["kind"] for r in rows], ["resumed", "paused", "edited", "created"]
        )
        self.assertEqual([r["version"] for r in rows], [5, 4, 3, 2])
        self.assertIsNone(rows[-1]["before"])
        self.assertEqual(rows[2]["before"]["hourly"], 3001)
        self.assertEqual(rows[2]["after"]["hourly"], 4500)
        self.assertEqual(rows[2]["offer"], offer)
        self.assertEqual(
            tests.api(self.teacher, self.path + "?kind=paused")["items"], [rows[1]]
        )
        self.assertEqual(tests.api(self.teacher, self.path + "?page=2")["items"], [])
        tests.api(self.p, self.path, status=403)
        self.assertEqual(tests.api(tests.login(5, "teacher"), self.path)["items"], [])
        for query in (
            "?kind=invalid",
            "?page=0",
            "?page=1&page=2",
            "?q=%20",
            "?owner=1",
        ):
            tests.api(self.teacher, self.path + query, status=422)

    def test_R050_failed_revision_rolls_back_offer(self):
        identifier = self.save()["id"]
        with patch("core.price_history.record", side_effect=IntegrityError):
            self.save(409, version=2, hourly=9000)
        self.assertEqual(Offer.objects.get(pk=identifier).hourly, 3001)
        self.assertEqual(PriceRevision.objects.filter(offer_id=identifier).count(), 1)
