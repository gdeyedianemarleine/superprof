"""Les favoris ne forment jamais un second canal de suivi des enseignants."""

from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

from django.db import connection, connections
from django.test import TransactionTestCase
from django.test.utils import CaptureQueriesContext

from . import tests
from .common import mins, now
from .favorites import listing
from .models import Account, Block, Event, Favorite, Offer, Presence, Search

BASE = "me/favorites"


class FavoritesTests(TransactionTestCase):
    search = tests.Pilot.search

    def setUp(self):
        tests.Pilot.setUp(self)
        self.owner = Account.objects.get(name="Mariam K.")
        self.tutor = Account.objects.get(name="Awa K.")
        result = self.search()
        self.payload = dict(search=result["id"], offer=result["items"][0]["id"])
        self.second = self.payload | dict(offer=result["items"][1]["id"])
        self.path = f"{BASE}/{self.tutor.pk}"

    def test_only_public_profile_after_search_and_presence_end(self):
        public = tests.api(
            self.p,
            f"searches/{self.payload['search']}/profile?offer={self.payload['offer']}",
        )
        del public["offer"]
        count = Event.objects.count()
        for _ in range(2):
            self.assertEqual(
                tests.api(self.p, BASE, self.payload),
                dict(tutor=str(self.tutor.pk), saved=True),
            )
        self.assertEqual(Favorite.objects.count(), 1)
        snapshot = tests.api(self.p, BASE)
        self.assertEqual(
            snapshot, dict(items=[dict(available=True, **public)], limit=50)
        )
        Presence.objects.all().delete()
        Search.objects.all().delete()
        self.assertEqual(tests.api(tests.login(0, "parent"), BASE), snapshot)
        self.assertEqual(Event.objects.count(), count)
        self.assertFalse(tests.api(self.other, BASE)["items"])
        tests.api(self.other, self.path, {}, method="delete")
        self.assertEqual(tests.api(self.p, BASE), snapshot)
        for _ in range(2):
            self.assertEqual(
                tests.api(self.p, self.path, {}, method="delete"),
                dict(tutor=str(self.tutor.pk), saved=False),
            )
        self.assertFalse(Favorite.objects.exists())

    def test_rejects_unscoped_or_expired_search(self):
        for actor in (self.teacher, tests.login(7, "admin")):
            tests.api(actor, BASE, status=403)
            tests.api(actor, BASE, self.payload, 403)
            tests.api(actor, self.path, {}, 403, method="delete")
        for actor in (self.other, tests.login(0, "parent")):
            tests.api(actor, BASE, self.payload, 404)
        for body in (
            {"tutor": str(self.tutor.pk)},
            self.payload | dict(owner="autre"),
            self.payload | dict(offer=None),
        ):
            tests.api(self.p, BASE, body, 422)
        tests.api(self.p, BASE, self.payload | dict(offer=str(uuid4())), 404)
        outside = self.search(budget=4900)
        tests.api(self.p, BASE, self.payload | dict(search=outside["id"]), 404)
        Search.objects.filter(pk=self.payload["search"]).update(expires=now() - mins(1))
        tests.api(self.p, BASE, self.payload, 410)
        self.assertFalse(Favorite.objects.exists())

    def test_block_or_withdrawal_hides_profile_without_disclosing_why(self):
        tests.api(self.p, BASE, self.payload)
        hidden = [dict(tutor=str(self.tutor.pk), available=False)]
        for owner, target in ((self.owner, self.tutor), (self.tutor, self.owner)):
            block = Block.objects.create(owner=owner, target=target)
            self.assertEqual(tests.api(self.p, BASE)["items"], hidden)
            tests.api(self.p, BASE, self.payload, 404)
            block.delete()
        for field in ("active", "approved"):
            Account.objects.filter(pk=self.tutor.pk).update(**{field: False})
            self.assertEqual(tests.api(self.p, BASE)["items"], hidden)
            tests.api(self.p, BASE, self.payload, 404)
            Account.objects.filter(pk=self.tutor.pk).update(**{field: True})
        Account.objects.filter(pk=self.tutor.pk).update(fixture=False)
        self.assertEqual(tests.api(self.p, BASE)["items"], [])
        tests.api(self.p, BASE, self.payload, 404)
        Account.objects.filter(pk=self.tutor.pk).update(fixture=True)
        Offer.objects.filter(tutor=self.tutor).update(active=False)
        self.assertEqual(tests.api(self.p, BASE)["items"], hidden)
        tests.api(self.p, self.path, method="delete")
        self.assertFalse(Favorite.objects.exists())

    def test_public_refresh_is_batched_and_excludes_private_columns(self):
        tests.api(self.p, BASE, self.payload)
        tests.api(self.p, BASE, self.second)
        Account.objects.filter(pk=self.tutor.pk).update(
            name="Awa Kouamé", bio="Mon numéro 0700000000", language="test@exemple.ci"
        )
        Offer.objects.filter(pk=self.payload["offer"]).update(hourly=4800)
        with CaptureQueriesContext(connection) as captured:
            result = listing(self.owner)
        self.assertEqual(len(captured), 2)
        for table in (
            "core_presence",
            "core_session",
            "core_home",
            "core_search",
            '"phone"',
            '"calendar"',
        ):
            self.assertNotIn(table, str(captured.captured_queries))
        self.assertEqual(len(result["items"]), 2)
        item = result["items"][1]
        self.assertEqual(item["name"], "Awa K.")
        self.assertEqual(item["bio"], "Coordonnées masquées")
        self.assertEqual(item["language"], "Coordonnées masquées")
        row = next(o for o in item["offers"] if o["id"] == self.payload["offer"])
        self.assertEqual(row["hourly"], 4800)

    @patch("core.favorites.MAX_FAVORITES", 1)
    def test_concurrent_quota_and_retry(self):
        barrier = Barrier(2)

        def save(body):
            try:
                barrier.wait(timeout=10)
                return self.p.post(
                    "/api/v1/" + BASE,
                    body,
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            statuses = list(pool.map(save, [self.payload, self.second]))
        self.assertEqual(sorted(statuses), [200, 409])
        tests.api(self.p, BASE, [self.payload, self.second][statuses.index(200)])
        self.assertEqual(Favorite.objects.count(), 1)
