from datetime import timedelta
from unittest.mock import patch

from django.test import TransactionTestCase

from . import tests, test_learning_monitor
from .models import Account, ReviewModeration
from .quality_insights import ROOT


class QualityInsightsTest(TransactionTestCase):
    reserve = tests.Pilot.reserve
    setUp = test_learning_monitor.LearningMonitorTests.setUp
    add = test_learning_monitor.LearningMonitorTests.add

    def read(self):
        with patch("core.quality_insights.now", return_value=self.stamp):
            return tests.api(self.admin, ROOT + "?months=3")["items"]

    def fill(self):
        entries = []
        for i in range(5):
            teacher = Account.objects.create(
                phone=f"+22507999999{i:02d}", roles=["teacher"], approved=True
            )
            entries.append(
                self.add(i, tutor=teacher, rating=4, review="Avis confidentiel")
            )
        return entries

    def test_months_and_no_text(self):
        entries = self.fill()
        rows = self.read()
        self.assertEqual(
            [row["month"] for row in rows], ["2025-12", "2025-11", "2025-10"]
        )
        self.assertNotIn("confidentiel", str(rows))
        self.assertEqual(rows[0]["reviews"], dict(high=5, other=0))
        self.assertEqual(rows[0]["reports"]["guided"], 5)
        self.assertIsNone(rows[1]["reviews"])
        ReviewModeration.objects.create(booking=entries[0])
        self.assertIsNone(self.read()[0]["reviews"])

    def test_small_group_hides_whole_distribution(self):
        self.fill()
        self.add(6, rating=1, observation="seul")
        self.add(7, rating=5, closed=self.stamp - timedelta(days=50))
        rows = self.read()
        self.assertIsNone(rows[0]["reviews"])
        self.assertIsNone(rows[0]["reports"])
        self.assertIsNone(rows[1]["reviews"])

    def test_distinct_teachers_required(self):
        for i in range(6):
            self.add(i, rating=5)
        self.assertIsNone(self.read()[0]["reviews"])
        self.assertIsNone(self.read()[0]["reports"])

    def test_staff_scope_and_closed_windows(self):
        tests.api(self.p, ROOT, status=403)
        tests.api(self.teacher, ROOT, status=403)
        for query in ("?months=1", "?months=6&months=3", "?area=x"):
            tests.api(self.admin, ROOT + query, status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ROOT, status=403)
