from datetime import timedelta
from unittest.mock import patch

from django.core.management import call_command
from django.test import TestCase
from django.utils.timezone import localdate

from .coverage_map import ROOT
from .coverage_models import SearchCoverage
from .models import Account, Offer, ServiceZone, Session, Subject
from .tests import api, login


class CoverageMapTest(TestCase):
    def setUp(self):
        call_command("demo")
        self.admin = login(7, "admin")
        self.parent = login(0, "parent")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.filter(roles=["admin"]).update(fixture=False)
        Session.objects.filter(role="admin").update(sms_verified=True)
        self.subject = Subject.objects.filter(active=True).first()

    def add(self, name, days=0, eligible=True, fixture=False):
        return SearchCoverage.objects.create(
            day=localdate() - timedelta(days=days),
            fixture=fixture,
            area=name,
            subject=self.subject.title,
            searches=25,
            empty=4,
            eligible=eligible,
        )

    def test_web_only_and_filters(self):
        api(self.parent, ROOT, status=403)
        api(self.admin, ROOT + "?days=7&days=30", status=422)
        api(self.admin, ROOT + "?days=3", status=422)
        api(self.admin, ROOT + "?area=Cocody", status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        api(self.admin, ROOT, status=403)

    def test_no_home_points_no_small_group_no_fixtures(self):
        self.add("Cocody", eligible=False)
        self.add("Cocody", fixture=True)
        self.add("Cocody", days=8)
        self.add("Hors catalogue")
        self.assertFalse(api(self.admin, ROOT + "?days=7")["items"])
        report = api(self.admin, ROOT)
        self.assertTrue(report["grid"])
        self.assertEqual(report["threshold"], 5)
        self.assertEqual(
            report["items"],
            [
                dict(
                    area="Cocody",
                    lon=-3.99,
                    lat=5.35,
                    supply=None,
                    radiusMeters=None,
                    travelXof=None,
                    demand=25,
                    empty=4,
                    emptyRateBp=1600,
                    priority=1,
                )
            ],
        )

    def test_supply_counts_distinct_teachers_and_current_zones(self):
        def teacher(i):
            return Account.objects.create(
                phone=f"+225070001{i:04d}",
                roles=["teacher"],
                approved=True,
            )

        def offer(account, area):
            Offer.objects.create(
                tutor=account,
                subject=self.subject,
                grade="5e",
                area=area,
                hourly=3000,
                travel=0,
                radius=4000,
                durations=[60],
            )

        for i in range(4):
            user = teacher(i)
            offer(user, "Angré")
            offer(user, "Cocody")
        self.assertFalse(api(self.admin, ROOT)["items"])
        fifth = teacher(5)
        offer(fifth, "Cocody")
        item = api(self.admin, ROOT)["items"][0]
        self.assertEqual(
            (item["supply"], item["demand"], item["empty"]), (5, None, None)
        )
        self.assertEqual((item["radiusMeters"], item["travelXof"]), (4000, 0))
        self.assertIsNone(item["priority"])
        self.assertIsNone(item["emptyRateBp"])
        fifth.approved = False
        fifth.save()
        self.assertFalse(api(self.admin, ROOT)["items"])

    def test_grand_lahou_uses_catalog_center(self):
        zone = ServiceZone.objects.create(
            fixture=False,
            label="Grand-Lahou · Centre",
            place=2288105,
            locality="Grand-Lahou",
            key="grandlahoucentre",
            lat=5.12555,
            lon=-4.72344,
        )
        self.add("Grand-Lahou")
        row = api(self.admin, ROOT)["items"][0]
        self.assertEqual((row["lat"], row["lon"]), (5.14, -5.02))
        zone.active = False
        zone.save()
        self.assertFalse(api(self.admin, ROOT)["items"])

    def test_bands_weight_tutors_equally_and_suppress_each_small_measure(self):
        users = [
            Account.objects.create(
                phone=f"+225070003{i:04d}", roles=["teacher"], approved=True
            )
            for i in range(5)
        ]

        def publish(i, grade, radius, travel, active=True):
            return Offer.objects.create(
                tutor=users[i],
                subject=self.subject,
                area="Cocody",
                grade=grade,
                hourly=4000,
                durations=[60],
                active=active,
                radius=radius,
                travel=travel,
            )

        for i in range(4):
            publish(i, "4e", 2000, 0)
        for g in ["3e", "4e", "5e"]:
            publish(4, g, 10000, 3200)
        publish(4, "6e", 2000, 400)
        publish(1, "2nde", 10000, 100000, active=False)
        # (4 x 2 000 + 8 000) / 5 = 3 200 m et 2 500 / 5 = 500 F.
        row = api(self.admin, ROOT)["items"][0]
        self.assertEqual((row["radiusMeters"], row["travelXof"]), (3000, 500))
        self.assertNotIn(str(users[0].pk), str(row))
        Offer.objects.filter(tutor=users[1]).update(radius=0)
        row = api(self.admin, ROOT)["items"][0]
        self.assertIsNone(row["radiusMeters"])
        self.assertEqual(row["travelXof"], 500)
        Offer.objects.filter(tutor=users[1]).update(radius=5000, travel=100001)
        row = api(self.admin, ROOT)["items"][0]
        self.assertEqual(row["radiusMeters"], 3000)
        self.assertIsNone(row["travelXof"])
        self.assertEqual(row["supply"], 5)
        Offer.objects.filter(tutor__in=users).update(radius=10000, travel=100000)
        row = api(self.admin, ROOT)["items"][0]
        self.assertEqual((row["radiusMeters"], row["travelXof"]), (9000, 99500))

    def test_priority_volume_then_exact_ratio_and_ties(self):
        groups = [
            ("A", 100, 17),
            ("B", 20, 5),
            ("C", 6, 5),
            ("D", 6, 5),
            ("E", 10, 0),
            ("F", 4, 4),
            ("G", 10, 11),
        ]
        for name, total, empty in groups:
            entry = self.add(name)
            entry.searches = total
            entry.empty = empty
            entry.save()
        self.add("B", days=1, eligible=False)
        self.add("C", days=12)
        with patch(
            "core.coverage_map.centers",
            return_value={name: (-4, 5) for name, _, _ in groups},
        ):
            rows = api(self.admin, ROOT + "?days=7")["items"]
        self.assertEqual(
            [(x["area"], x["priority"], x["emptyRateBp"]) for x in rows],
            [
                ("A", 1, 1700),
                ("C", 2, 8333),
                ("D", 2, 8333),
                ("B", 4, 2500),
                ("E", None, 0),
            ],
        )
