"""Recette transversale des avis publics, de l'assistance et des indicateurs."""

from io import StringIO
from math import isfinite
from unittest.mock import patch
from urllib.parse import urlparse

from django.core.management import call_command
from django.test import Client, TransactionTestCase

from . import test_supervision as baseline
from .models import Account, Booking, Event


class Supervision4(TransactionTestCase):
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    quote_data = baseline.Supervision.quote_data
    reserve = baseline.Supervision.reserve
    act = baseline.Supervision.act
    finish = baseline.Supervision.finish

    def setUp(self):
        baseline.Supervision.setUp(self)
        self.admin = self.connect(7, "admin")
        self.support = self.connect(3, "support")
        self.wording = "Une explication progressive et des exemples clairs."
        self.reason = "Motif confidentiel du professeur"
        self.decision = "Réponse privée du modérateur"
        self.appeal = "Précision confidentielle du parent"

    def card(self):
        # Une autre famille recherche le même professeur à une date libre.
        query = dict(
            self.filters,
            home=self.request(self.other, "addresses")[0]["id"],
            start=self.start.isoformat(),
        )
        cards = self.request(self.other, "searches", query)["items"]
        self.assertEqual(len(cards), 1)
        return cards[0]

    def check_public(self, published):
        card = self.card()
        self.assertEqual(card["count"], int(published))
        if published:
            self.assertEqual(card["reviews"], [{"rating": 5, "review": self.wording}])
        else:
            self.assertEqual(card["reviews"], [])
        for marker in [
            self.reason,
            self.decision,
            self.appeal,
            self.goal,
            self.child["nickname"],
            str(Booking.objects.get().pk),
        ]:
            self.assertNotIn(marker, str(card))

    def publish(self):
        self.finish(False)
        self.act(self.p, "review", rating=5, text=self.wording)
        b = Booking.objects.get()
        self.report_path = f"reviews/{b.pk}/report"
        self.report = dict(version=b.version, reason=self.reason)

    def signal(self):
        self.publish()
        self.check_public(True)
        case = self.request(self.t, self.report_path, self.report)
        self.assertEqual(case["state"], "Signalé")
        self.case_path = "admin/reviews/" + case["id"]
        self.appeal_path = f"reviews/{case['id']}/appeal"
        self.check_public(False)
        return case

    def test_review_requires_valid_completed_lesson(self):
        self.reserve()
        self.act(self.p, "review", 409, rating=5, text=self.wording)
        self.assertIsNone(Booking.objects.get().rating)

    def test_rating_validation_and_uniqueness(self):
        self.finish(False)
        for score in [0, 6, True, 1.0, "4"]:
            self.act(self.p, "review", 422, rating=score, text=self.wording)
        self.act(self.t, "review", 409, rating=5, text=self.wording)
        self.act(self.other, "review", 404, rating=5, text=self.wording)
        self.act(self.p, "review", rating=5, text=self.wording)
        self.act(self.p, "review", 409, rating=1, text="Doublon")
        self.check_public(True)

    def test_review_report_scope_and_confidentiality(self):
        self.publish()
        self.request(self.p, self.report_path, self.report, 403)
        self.request(self.connect(5, "teacher"), self.report_path, self.report, 404)
        self.request(self.t, self.report_path, dict(self.report, reason=" "), 422)
        self.check_public(True)
        self.request(self.t, self.report_path, self.report)
        self.request(self.t, self.report_path, self.report, 409)
        self.check_public(False)
        self.request(self.admin, "admin/reviews", status=403)
        rows = self.request(self.support, "admin/reviews")
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["reason"], self.reason)
        self.assertEqual(rows[0]["review"], self.wording)
        for marker in [self.goal, self.child["nickname"], "instructions", "correction"]:
            self.assertNotIn(marker, str(rows))
        self.assertNotIn(self.reason, str(self.request(self.p, "bookings")))
        self.assertNotIn(self.wording, str(self.request(self.t, "bookings")))

    def test_review_appeal_preserves_lesson_and_private_text(self):
        case = self.signal()
        decide = dict(version=case["version"], decision=self.decision, hide=True)
        self.request(self.support, self.case_path, dict(decide, decision=""), 422)
        hidden = self.request(self.support, self.case_path, decide)
        self.assertEqual(hidden["state"], "Masqué")
        self.request(self.support, self.case_path, decide, 409)
        self.check_public(False)
        reason = dict(version=hidden["version"], reason=self.appeal)
        self.request(self.other, self.appeal_path, reason, 404)
        appeal = self.request(self.p, self.appeal_path, reason)
        self.assertEqual(appeal["state"], "Réexamen")
        self.check_public(False)
        final = self.request(
            self.support,
            self.case_path,
            dict(decide, version=appeal["version"], hide=False),
        )
        self.assertEqual(final["state"], "Rétabli")
        self.request(
            self.p, self.appeal_path, dict(reason, version=final["version"]), 409
        )
        self.check_public(True)
        self.assertEqual(Booking.objects.get().state, "Terminée")
        teacher = self.request(self.t, "bookings")
        for marker in [self.decision, self.appeal]:
            self.assertNotIn(marker, str(teacher))
        journal = self.request(self.admin, "admin/audit")
        for marker in [self.wording, self.decision, self.reason, self.appeal]:
            self.assertNotIn(marker, str(journal))
            self.assertNotIn(
                marker, str(list(Event.objects.values_list("action", flat=True)))
            )

    def test_review_quarantine_survives_staff_outage(self):
        staff = Account.objects.filter(roles__contains=["support"])
        staff.update(active=False)
        case = self.signal()
        call_command("assign_reviews", stdout=StringIO())
        self.check_public(False)
        staff.update(active=True)
        call_command("assign_reviews", stdout=StringIO())
        pending = self.request(self.support, "admin/reviews")
        self.assertEqual([item["id"] for item in pending], [case["id"]])
        self.assertGreater(pending[0]["version"], case["version"])
        self.check_public(False)

    def test_second_moderator_cannot_handle_case(self):
        case = self.signal()
        Account.objects.create(
            name="Agent témoin", phone="+2250700000008", roles=["support"], fixture=True
        )
        unassigned = self.connect(8, "support")
        self.assertEqual(self.request(unassigned, "admin/reviews"), [])
        self.request(
            unassigned,
            self.case_path,
            dict(version=case["version"], hide=False, decision="Reçu"),
            404,
        )
        self.check_public(False)
        self.assertEqual(
            self.request(self.support, "admin/reviews")[0]["state"], "Signalé"
        )

    def test_education_is_admin_only(self):
        for user in [self.support, self.p, self.t, self.connect(2, "verifier")]:
            self.request(user, "admin/education", status=403)
        self.request(Client(), "admin/education", status=401)

    def test_education_aggregates_only(self):
        self.reserve()
        with patch(
            "socket.create_connection",
            side_effect=AssertionError("Aucun appel à la source en ligne attendu"),
        ):
            snapshot = self.request(self.admin, "admin/education")
        self.assertEqual(snapshot["country"], "CIV")
        self.assertIs(type(snapshot["cached"]), bool)
        self.assertTrue(snapshot["retrieved_at"])
        self.assertTrue(snapshot["indicators"])
        for url in [
            snapshot["source_url"],
            *[x["url"] for x in snapshot["indicators"]],
        ]:
            source = urlparse(url)
            self.assertEqual(source.scheme, "https")
            self.assertTrue(
                source.hostname == "worldbank.org"
                or source.hostname.endswith(".worldbank.org")
            )
        for item in snapshot["indicators"]:
            self.assertTrue(item["code"] and item["label"] and item["unit"])
            self.assertTrue(isfinite(item["value"]))
            years = [int(x["year"]) for x in item["history"]]
            self.assertEqual(len(years), len(set(years)))
            self.assertEqual(int(item["year"]), max(years))
            latest = max(item["history"], key=lambda x: int(x["year"]))
            self.assertEqual(item["value"], latest["value"])
        for marker in [
            self.goal,
            self.child["nickname"],
            self.child["id"],
            self.filters["home"],
            str(Booking.objects.get().pk),
            "instructions",
        ]:
            self.assertNotIn(marker, str(snapshot))
