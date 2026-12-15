"""Contrôles indépendants des recherches, des incidents et des validations."""

from base64 import b64encode
from datetime import timedelta
from unittest.mock import patch

from django.contrib.gis.geos import Point
from django.test import TransactionTestCase
from django.utils.timezone import now

from . import test_supervision as baseline
from .models import (
    Account,
    Allocation,
    Booking,
    Event,
    Offer,
    Presence,
    Reminder,
    Search,
    Ticket,
)


class Supervision7(TransactionTestCase):
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    quote_data = baseline.Supervision.quote_data
    reserve = baseline.Supervision.reserve
    act = baseline.Supervision.act
    setUp = baseline.Supervision.setUp

    def test_unavailable_combination_fails_before_search_is_saved(self):
        offers = Offer.objects.filter(
            subject__title=self.filters["subject"], grade="3e"
        )
        offers.update(durations=[60])
        for change in [
            {},
            dict(grade="Terminale"),
            dict(subject="Matière inexistante"),
            dict(duration=60, start=(now() - timedelta(hours=1)).isoformat()),
        ]:
            self.request(self.p, "searches", dict(self.filters, **change), 422)
        offers.update(active=False)
        self.request(self.p, "searches", dict(self.filters, duration=60), 422)
        self.assertFalse(Search.objects.exists())

    def test_supported_but_unavailable_is_a_valid_empty_search(self):
        Offer.objects.filter(subject__title=self.filters["subject"]).update(
            area="Angré"
        )
        for extra in [{}, dict(start=self.start.isoformat())]:
            result = self.request(self.p, "searches", dict(self.filters, **extra))
            self.assertEqual(result["items"], [])
            self.assertTrue(Search.objects.filter(pk=result["id"]).exists())

    def test_combined_filters_never_relax_on_refresh(self):
        # Le tarif de la seule offre à 5 000 F inclut 500 F de déplacement.
        Presence.objects.filter(tutor__name="Awa K.").update(
            point=Point(-3.99, 5.38, srid=4326)
        )
        strict = dict(self.filters, language="Français")
        for change in [
            {},
            dict(radius=5000, budget=4999),
            dict(radius=5000, language="Baoulé"),
        ]:
            query = dict(strict, **change)
            empty = self.request(self.p, "searches", query)
            self.assertEqual(empty["items"], [])
            fresh = self.request(self.p, "searches/" + empty["id"])
            self.assertEqual(fresh["items"], [])
            self.assertEqual(
                Search.objects.get(pk=empty["id"]).filters,
                {k: v for k, v in query.items() if k != "home"},
            )
        explicit = self.request(self.p, "searches", dict(strict, radius=5000))
        self.assertEqual(len(explicit["items"]), 1)
        self.assertEqual(explicit["items"][0]["price"]["total"], 5000)
        self.assertEqual(explicit["items"][0]["band"], "2 à 5 km")

    def upload(self, kind):
        self.request(
            self.t, "documents", dict(kind=kind, data=b64encode(b"%PDF-test").decode())
        )

    def application(self):
        rows = self.request(self.reviewer, "admin/applications")
        return next(row for row in rows if row["name"] == "Awa K.")

    def prepare_review(self):
        self.reviewer = self.connect(2, "verifier")
        self.upload("Identité")
        self.upload("Diplôme")
        row = self.application()
        self.decision_path = f"admin/applications/{row['id']}/decision"
        by_kind = {x["kind"]: x["id"] for x in row["docs"]}
        self.checks = dict(
            identity=by_kind["Identité"], diploma=by_kind["Diplôme"], profile=True
        )
        self.decision = dict(
            approve=True,
            version=row["version"],
            reason="Pièces et présentation contrôlées",
            checks=self.checks,
        )

    def test_mandatory_checks_are_bound_to_assigned_verifier(self):
        self.prepare_review()
        self.request(self.connect(3, "support"), self.decision_path, self.decision, 403)
        self.request(self.reviewer, self.decision_path, self.decision, 422)
        self.request(self.reviewer, "documents/" + self.checks["identity"])
        self.request(self.reviewer, self.decision_path, self.decision, 422)
        self.request(self.reviewer, "documents/" + self.checks["diploma"])
        for change in [
            dict(checks=dict(self.checks, profile=False)),
            dict(checks=dict(self.checks, diploma=self.checks["identity"])),
            dict(checks={}, checked=True),
            dict(reason=" "),
            dict(reason="x" * 401),
        ]:
            self.request(
                self.reviewer, self.decision_path, dict(self.decision, **change), 422
            )
        self.assertFalse(self.application()["approved"])
        self.request(self.reviewer, self.decision_path, self.decision)
        self.assertTrue(self.application()["approved"])
        self.quote_data(planned=True)

    def test_replaced_document_requires_fresh_review(self):
        self.prepare_review()
        for kind in ("identity", "diploma"):
            self.request(self.reviewer, "documents/" + self.checks[kind])
        self.upload("Diplôme")
        self.request(self.reviewer, self.decision_path, self.decision, 409)
        newer = self.application()
        self.assertEqual(newer["version"], self.decision["version"] + 1)
        old_checks = dict(self.decision, version=newer["version"])
        self.request(self.reviewer, self.decision_path, old_checks, 422)
        new_doc = next(doc["id"] for doc in newer["docs"] if doc["kind"] == "Diplôme")
        valid = dict(old_checks, checks=dict(self.checks, diploma=new_doc))
        self.request(self.reviewer, self.decision_path, valid, 422)
        self.assertFalse(self.application()["approved"])
        self.request(self.reviewer, "documents/" + new_doc)
        self.request(self.reviewer, self.decision_path, valid)
        self.assertTrue(self.application()["approved"])

    def test_verifier_cannot_inherit_another_agents_read_receipts(self):
        self.prepare_review()
        for kind in ("identity", "diploma"):
            self.request(self.reviewer, "documents/" + self.checks[kind])
        substitute = Account.objects.create(
            name="Vérificateur témoin",
            roles=["verifier"],
            fixture=True,
            phone="+2250700000008",
        )
        Account.objects.filter(name="Awa K.").update(reviewer=substitute)
        next_reviewer = self.connect(8, "verifier")
        self.request(self.reviewer, self.decision_path, self.decision, 404)
        self.request(next_reviewer, self.decision_path, self.decision, 422)
        self.request(self.reviewer, "documents/" + self.checks["identity"], status=404)
        self.assertFalse(self.request(self.t, "me")["approved"])

    def confirm(self):
        self.reserve(planned=True)
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.assertTrue(Allocation.objects.exclude(reserved=None).exists())
        self.assertTrue(Reminder.objects.exists())
        self.payment = Booking.objects.get().payment

    def test_teacher_cancellation_frees_slot_and_protects_private_reason(self):
        self.confirm()
        reason = "Motif personnel confidentiel"
        self.act(self.other, "cancel", 404, reason=reason)
        self.act(self.t, "cancel", 422, reason=" ")
        with patch("core.lessons.now", return_value=self.start):
            self.request(self.t, self.path + "/meeting")
            self.act(self.t, "cancel", reason=reason)
            self.request(self.t, self.path + "/meeting", status=403)
        parent = self.request(self.p, "bookings")[0]
        teacher = self.request(self.t, "bookings")[0]
        self.assertEqual(parent["state"], "Annulée")
        self.assertEqual(parent["cancelled_by"], "teacher")
        self.assertNotIn(reason, str(parent))
        self.assertEqual(teacher["cancel_reason"], reason)
        self.assertEqual(Booking.objects.get().payment, self.payment)
        self.assertFalse(Allocation.objects.exists())
        self.assertFalse(Reminder.objects.exists())
        self.assertFalse(Event.objects.filter(action__contains=reason).exists())
        self.reserve(planned=True)
        self.assertEqual(Booking.objects.count(), 2)

    def test_parent_cancellation_at_request_stage(self):
        self.reserve(planned=True)
        reason = "Imprévu familial confidentiel"
        self.act(self.p, "cancel", reason=reason)
        self.assertEqual(self.request(self.p, "bookings")[0]["cancel_reason"], reason)
        teacher = self.request(self.t, "bookings")[0]
        self.assertEqual(teacher["cancelled_by"], "parent")
        self.assertNotIn(reason, str(teacher))
        self.assertFalse(Allocation.objects.exists())

    def test_absence_grace_period_and_private_reply(self):
        self.confirm()
        reason = "Déclaration réservée de la famille"
        reply = "Réponse réservée du professeur"
        threshold = self.start + timedelta(minutes=15)
        with patch("core.lessons.now", return_value=threshold - timedelta(seconds=1)):
            self.act(self.p, "absence", 409, reason=reason)
            self.assertFalse(Ticket.objects.exists())
        with patch("core.lessons.now", return_value=threshold):
            self.act(self.p, "absence", reason=reason)
            self.act(self.t, "absence", 409, reason=reply)
            self.act(self.p, "absence_reply", 409, reason=reply)
            self.act(self.other, "absence_reply", 404, reason=reply)
            teacher = self.request(self.t, "bookings")[0]
            self.assertTrue(teacher["absence"]["can_reply"])
            self.assertNotIn(reason, str(teacher))
            self.act(self.t, "absence_reply", 422, reason=" ")
            self.act(self.t, "absence_reply", reason=reply)
            self.act(self.t, "absence_reply", 409, reason=reply)
        self.assertEqual(Ticket.objects.count(), 1)
        parent = self.request(self.p, "bookings")[0]
        teacher = self.request(self.t, "bookings")[0]
        self.assertEqual(parent["absence"]["author"], "parent")
        self.assertEqual(parent["absence"]["reason"], reason)
        self.assertNotIn(reply, str(parent))
        self.assertFalse(teacher["absence"]["can_reply"])
        self.assertEqual(teacher["absence"]["reply"], reply)
        self.assertNotIn(reason, str(teacher))
        self.assertEqual(Booking.objects.get().payment, self.payment)
        self.assertEqual(Booking.objects.get().state, "Confirmée")
        for text in [reason, reply]:
            self.assertFalse(Event.objects.filter(action__contains=text).exists())
        self.act(self.p, "block", reason="Suspendre le contact")
        for user in [self.p, self.t]:
            self.assertIsNone(self.request(user, "bookings")[0]["absence"])

    def test_support_must_refresh_after_family_reply(self):
        self.confirm()
        support = self.connect(3, "support")
        reason = "Déclaration privée du répétiteur"
        reply = "Réponse confidentielle de la famille"
        with patch("core.lessons.now", return_value=self.start + timedelta(minutes=16)):
            self.act(self.t, "absence", reason=reason)
            initial = self.request(support, "admin/tickets")[0]
            self.act(self.p, "absence_reply", reason=reply)
        case = self.request(support, "admin/tickets")[0]
        self.assertEqual(case["kind"], "absence")
        self.assertEqual(case["reason"], reason)
        self.assertEqual(case["reply"], reply)
        self.assertTrue(case["replied_at"])
        self.assertGreater(case["version"], initial["version"])
        self.request(self.p, "admin/tickets", status=403)
        path = "admin/tickets/" + case["id"]
        decision = dict(
            state="Décision", decision="Les deux déclarations ont été examinées."
        )
        self.request(support, path, decision, 409)
        self.request(support, path, dict(decision, version=initial["version"]), 409)
        self.request(support, path, dict(decision, version=case["version"]))
        for user in [self.p, self.t]:
            entry = self.request(user, "bookings")[0]["absence"]
            self.assertEqual(entry["decision"], decision["decision"])
        self.assertEqual(Booking.objects.get().payment, self.payment)
