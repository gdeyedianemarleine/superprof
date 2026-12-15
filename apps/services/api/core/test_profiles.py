"""F10 et F12. Un profil est limité à une recherche autorisée du parent."""

from uuid import uuid4
from django.test import TransactionTestCase

from . import tests
from .common import mins, now
from .models import Account, Block, Offer, Presence, Search, Subject


class ProfileTests(TransactionTestCase):
    search = tests.Pilot.search

    def setUp(self):
        tests.Pilot.setUp(self)
        self.tutor = Account.objects.get(name="Awa K.")
        self.tutor.name = "Awa Konan"
        self.tutor.save(update_fields=["name"])
        self.snapshot = self.search()
        self.offer = self.snapshot["items"][0]["id"]
        self.base = f"searches/{self.snapshot['id']}/profile"
        self.url = f"{self.base}?offer={self.offer}"
        self.draft = dict(
            subject="Physique-chimie",
            grade="4e",
            area="Angré",
            hourly=3001,
            travel=500,
            radius=2000,
            durations=[90, 60],
            version=1,
        )

    def test_catalog_privacy_and_tariffs(self):
        self.assertEqual(self.snapshot["items"][0]["name"], "Awa K.")
        result = tests.api(self.p, self.url)
        self.assertEqual(
            set(result),
            {"name", "offer", "tutor", "bio", "language", "badges", "offers"},
        )
        self.assertEqual(result["name"], "Awa K.")
        self.assertNotIn("Konan", str(result))
        self.assertEqual(len(result["badges"]), 2)
        self.assertTrue(all("simulée" in b["scope"] for b in result["badges"]))
        self.assertTrue(all(b["scope"] for b in result["badges"]))
        self.assertEqual(len(result["offers"]), 3)
        row = next(x for x in result["offers"] if x["id"] == self.offer)
        self.assertEqual(
            set(row),
            {
                "id",
                "subject",
                "grade",
                "area",
                "hourly",
                "travel",
                "durations",
                "prices",
            },
        )
        self.assertIn(dict(duration=90, total=5000), row["prices"])
        Subject.objects.filter(title="Français").update(active=False)
        Offer.objects.filter(tutor=self.tutor, subject__title="Mathématiques").update(
            active=False
        )
        self.assertEqual(tests.api(self.p, self.url)["offers"], [row])

    def test_session_scope_and_current_eligibility(self):
        tests.api(self.teacher, self.url, status=403)
        for user in (self.other, tests.login(0, "parent")):
            tests.api(user, self.url, status=404)
        for suffix in (
            "",
            "?offer=bad",
            "?offer=" + self.offer + "&offer=" + self.offer,
        ):
            tests.api(self.p, self.base + suffix, status=422)
        tests.api(self.p, self.base + "?offer=" + str(uuid4()), status=404)
        other = self.search(budget=4900)
        tests.api(
            self.p, f"searches/{other['id']}/profile?offer={self.offer}", status=404
        )
        Presence.objects.filter(tutor=self.tutor).delete()
        tests.api(self.p, self.url, status=404)
        Search.objects.filter(pk=self.snapshot["id"]).update(expires=now() - mins(1))
        tests.api(self.p, self.url, status=410)

    def test_plan_without_gps_respects_block(self):
        Presence.objects.all().delete()
        future = self.search(start=(now() + mins(2880)).isoformat())
        path = f"searches/{future['id']}/profile?offer={self.offer}"
        self.assertEqual(tests.api(self.p, path)["offer"], self.offer)
        Block.objects.create(
            owner=self.tutor, target=Search.objects.get(pk=future["id"]).session.owner
        )
        tests.api(self.p, path, status=404)

    def test_preview_does_not_publish(self):
        tests.api(self.p, "me/offers/preview", self.draft, 403)
        before = Offer.objects.count()
        result = tests.api(self.teacher, "me/offers/preview", self.draft)
        self.assertEqual(Offer.objects.count(), before)
        self.assertIs(result["published"], False)
        self.assertEqual(result["area"], "Angré")
        self.assertEqual(result["radius"], 2000)
        self.assertEqual(
            result["prices"],
            [dict(duration=60, total=3501), dict(duration=90, total=5002)],
        )
        published = tests.api(self.teacher, "me/offers", self.draft, method="put")
        modified = self.draft | dict(version=2, hourly=4000)
        tests.api(self.teacher, "me/offers/preview", modified)
        saved = Offer.objects.get(pk=published["id"])
        self.assertEqual((saved.hourly, saved.version), (3001, 2))
        profile = tests.api(self.p, self.url)
        live = next(o for o in profile["offers"] if o["id"] == published["id"])
        self.assertEqual(result["prices"], live["prices"])

    def test_preview_and_save_match_errors(self):
        for invalid, status in [
            (dict(durations=[True]), 422),
            (dict(durations=[60, 60]), 422),
            (dict(area="Ailleurs"), 422),
            (dict(hourly=True), 422),
            (dict(radius=5000.0), 422),
            (dict(active="false"), 422),
            (dict(subject="Matière absente"), 404),
            (dict(version=2), 409),
            (dict(owner="tiers"), 422),
        ]:
            payload = self.draft | invalid
            tests.api(self.teacher, "me/offers/preview", payload, status)
            tests.api(self.teacher, "me/offers", payload, status, method="put")
