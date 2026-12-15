"""R151 à R157, R163 à R166, A151. Historique et pièces de reversement."""

from base64 import b64decode
from datetime import UTC, datetime
from unittest.mock import patch

from django.test import TransactionTestCase

from . import test_settlements, tests
from .models import Account, Event, Refund, Session, Settlement
from .payout_history import ADMIN, MINE


class PayoutHistoryTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    post = test_settlements.SettlementFlows.post

    def setUp(self):
        test_settlements.SettlementFlows.setUp(self)
        self.other_teacher = tests.login(5, "teacher")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)

    def test_totals_and_scope(self):
        row = self.post(amount=4500)
        report = tests.api(self.teacher, MINE)
        item = report["items"][0]
        self.assertEqual(
            report["totals"], dict(count=1, gross=5000, commission=500, paid=4500)
        )
        self.assertEqual(item["travel"], 500)
        self.assertEqual(tests.api(self.admin, ADMIN), report)
        self.assertFalse(tests.api(self.other_teacher, MINE)["items"])
        for secret in (
            self.owner.phone,
            str(self.c.request_id),
            str(self.b.tutor_id),
            row.external_hash,
            row.evidence_hash,
        ):
            self.assertNotIn(secret, str(report))
        tests.api(self.p, MINE, status=403)
        tests.api(self.teacher, ADMIN, status=403)
        tests.api(self.admin, MINE, status=403)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ADMIN, status=403)
        Session.objects.filter(role="teacher").update(sms_verified=False)
        tests.api(self.teacher, MINE, status=403)

    def test_calendar(self):
        for i, stamp in enumerate(
            [
                "2023-12-31T23:59",
                "2024-01-01T00:00",
                "2024-01-07T23:59",
                "2024-01-08T00:00",
                "2024-02-29T00:00",
            ]
        ):
            row = self.post(amount=100, commission=20, external_id=f"day-{i}")
            Settlement.objects.filter(pk=row.pk).update(
                created=datetime.fromisoformat(stamp).replace(tzinfo=UTC)
            )
        for period, count in [("day", 1), ("week", 2), ("month", 3), ("year", 4)]:
            data = tests.api(self.teacher, f"{MINE}?date=2024-01-01&period={period}")
            self.assertEqual(data["totals"]["count"], count)
            self.assertIsNone(data["items"][0]["travel"])
        self.assertEqual(
            tests.api(self.teacher, f"{MINE}?date=2024-02-29")["end"], "2024-02-29"
        )
        for params in (
            "period=all",
            "date=2023-02-29",
            "date=2025-13-01",
            "page=0",
            "page=1&page=2",
            "export=csv&page=1",
            "number=V-X",
            "teacher=x",
            "export=pdf",
        ):
            tests.api(self.admin, f"{ADMIN}?{params}", status=422)

    def test_exports_and_no_refunds(self):
        self.post()
        refund = Refund.objects.create(
            checkout=self.c, amount=1000, reason="Confidentiel"
        )
        self.post(
            amount=1000,
            commission=0,
            refund_id=refund.pk,
            beneficiary=self.owner.pk,
            external_id="refund",
        )
        items = tests.api(self.teacher, MINE)["items"]
        self.assertEqual(len(items), 1)
        number = items[0]["number"]
        export = tests.api(self.teacher, MINE + "?export=csv")["csv"]
        self.assertIn(number, export)
        self.assertNotIn(
            number, tests.api(self.other_teacher, MINE + "?export=csv")["csv"]
        )
        path = "?export=pdf&number=" + number
        for client, endpoint in ((self.admin, ADMIN), (self.teacher, MINE)):
            content = b64decode(tests.api(client, endpoint + path)["data"])
            self.assertTrue(content.startswith(b"%PDF"))
            self.assertIn(number.encode().hex().encode(), content)
        tests.api(self.other_teacher, MINE + path, status=404)
        tests.api(self.teacher, MINE + path + "&date=2000-01-01", status=404)
        Event.objects.filter(action="Confirmé par Jèko").delete()
        tests.api(self.teacher, MINE + path, status=404)
        self.assertFalse(tests.api(self.admin, ADMIN)["items"])

    def test_pagination_and_limit(self):
        for i in range(3):
            self.post(amount=500, commission=0, external_id=f"payment-{i}")
        with patch("core.payout_history.PAGE_SIZE", 2):
            first = tests.api(self.teacher, MINE)
            second = tests.api(self.teacher, MINE + "?page=2")
            self.assertEqual(first["totals"], second["totals"])
            self.assertEqual(first["totals"]["paid"], 1500)
            self.assertTrue(first["more"])
            self.assertFalse(second["more"])
            self.assertEqual(len(first["items"]), 2)
            self.assertEqual(len(second["items"]), 1)
            self.assertNotIn(second["items"][0], first["items"])
            tests.api(self.teacher, MINE + "?page=3", status=404)
            self.assertEqual(
                len(tests.api(self.teacher, MINE + "?export=csv")["csv"].splitlines()),
                4,
            )
            with patch("core.payout_history.MAX_CSV", 2):
                tests.api(self.teacher, MINE + "?export=csv", status=422)
