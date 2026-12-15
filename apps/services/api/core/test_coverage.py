"""F56. Conservation des compteurs et confidentialité des petits groupes."""

from datetime import timedelta
from types import SimpleNamespace
from urllib.parse import urlencode
from uuid import uuid4

from django.test import TransactionTestCase
from django.utils import timezone

from . import coverage, tests
from .common import now
from .coverage_models import SearchCoverage
from .models import Search, Subject


class Coverage(TransactionTestCase):
    search = tests.Pilot.search

    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.subject = self.filters["subject"]

    def read(self, **params):
        return tests.api(self.admin, "admin/coverage?" + urlencode(params))

    def add(
        self,
        *,
        area="Cocody",
        fixture=True,
        matched=False,
        subject=None,
        roles=None,
        days=0
    ):
        owner = SimpleNamespace(pk=uuid4(), fixture=fixture, roles=roles or ["parent"])
        coverage.record(
            SimpleNamespace(
                session=SimpleNamespace(owner=owner, role="parent"),
                home=SimpleNamespace(area=area),
                filters={"subject": subject or self.subject},
                created=now() - timedelta(days=days),
            ),
            matched,
        )

    def test_first_snapshot_only_and_distinct_parents(self):
        snapshot = self.search()
        self.assertTrue(snapshot["items"])
        tests.api(self.p, "searches/" + snapshot["id"])
        for _ in range(5):
            self.assertFalse(self.search(budget=1)["items"])
        cell = SearchCoverage.objects.get()
        self.assertEqual((cell.searches, cell.empty, len(cell.fingerprints)), (6, 5, 1))
        for _ in range(3):
            self.add(area="Angré")
        self.assertFalse(self.read()["items"])
        self.assertEqual(self.read()["totals"]["searches"], 0)
        self.add(matched=True)
        self.add()
        Search.objects.all().delete()
        cell.refresh_from_db()
        self.assertFalse(cell.fingerprints)
        view = self.read(area="Cocody", subject=self.subject)
        self.assertEqual(
            view["totals"], dict(searches=11, empty=9, matched=2, coverage=18)
        )
        self.assertEqual(
            view["items"], [dict(area="Cocody", subject=self.subject, **view["totals"])]
        )
        for key in (
            "lat",
            "lon",
            "fingerprints",
            "home",
            "owner",
            "session",
            "grade",
            "budget",
        ):
            self.assertNotIn(key, view["items"][0])

    def test_filtering_cannot_reveal_small_groups(self):
        subject, _ = Subject.objects.get_or_create(title="Anglais")
        for _ in range(5):
            self.add(matched=True, days=1)
            self.add(subject=subject.title)
            self.add(fixture=False)
            self.add(roles=["admin", "parent"])
        for _ in range(4):
            self.add(days=2)
        self.assertEqual(
            self.read()["totals"], dict(searches=10, empty=5, matched=5, coverage=50)
        )
        today = timezone.localdate()
        self.assertEqual(self.read(start=today)["totals"]["searches"], 5)
        self.assertEqual(self.read(subject=self.subject)["totals"]["empty"], 0)
        self.assertFalse(self.read(end=today - timedelta(days=2))["items"])
        self.assertEqual(
            self.read(end=today - timedelta(days=1))["totals"]["searches"], 5
        )
        coverage.cleanup()
        self.assertFalse(SearchCoverage.objects.filter(eligible=False).exists())
        self.assertEqual(self.read()["totals"]["searches"], 10)

    def test_role_and_filters(self):
        for client in (self.p, self.teacher, tests.login(3, "support")):
            tests.api(client, "admin/coverage", status=403)
        for query in (
            "phone=1",
            "area=inconnue",
            "subject=autre",
            "area=Cocody&area=Cocody",
            "start=2026-02-30",
            "start=2020-01-01&end=2021-01-01",
            "start=2025-01-03&end=2025-01-01",
        ):
            tests.api(self.admin, "admin/coverage?" + query, status=422)
