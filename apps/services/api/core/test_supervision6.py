"""Recette indépendante du dossier enseignant, des profils et des messages."""

from django.test import TransactionTestCase

from . import test_supervision as baseline
from .models import Account, Booking, Event, Message


class Supervision6(TransactionTestCase):
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    quote_data = baseline.Supervision.quote_data
    reserve = baseline.Supervision.reserve
    act = baseline.Supervision.act
    setUp = baseline.Supervision.setUp
    draft = "me/application-draft"
    fields = dict(
        name="Abla Exemple", bio="Brouillon pédagogique réservé", language="Baoulé"
    )

    def test_draft_survives_reconnection_outside_public_profile(self):
        self.request(self.p, self.draft, status=403)
        self.request(
            self.p, self.draft, dict(self.fields, version=0), 403, method="PUT"
        )
        self.assertEqual(self.request(self.t, self.draft)["version"], 0)
        self.request(self.t, self.draft, dict(self.fields, version=0), method="PUT")
        again = self.connect(1, "teacher")
        saved = self.request(again, self.draft)
        self.assertEqual(saved["version"], 1)
        for key, value in self.fields.items():
            self.assertEqual(saved[key], value)
        candidate = self.quote_data(planned=True)
        profile = f"searches/{candidate['search']}/profile?offer={candidate['offer']}"
        for page in [
            self.request(self.p, profile),
            self.request(self.connect(5, "teacher"), self.draft),
            self.request(self.connect(2, "verifier"), "admin/applications"),
            self.request(self.connect(7, "admin"), "admin/audit"),
        ]:
            self.assertNotIn(self.fields["bio"], str(page))
        self.assertTrue(self.request(self.t, "me")["approved"])

    def test_incomplete_draft_cannot_enter_review(self):
        partial = dict(self.fields, language="")
        self.request(self.t, self.draft, dict(partial, version=0), method="PUT")
        self.request(self.t, "tutors/applications", dict(partial, draft_version=1), 422)
        self.assertEqual(self.request(self.t, self.draft), dict(partial, version=1))
        Account.objects.filter(roles__contains=["verifier"]).update(active=False)
        self.request(self.t, self.draft, dict(self.fields, version=1), method="PUT")
        self.request(
            self.t, "tutors/applications", dict(self.fields, draft_version=2), 503
        )
        self.assertEqual(self.request(self.t, self.draft), dict(self.fields, version=2))
        self.assertTrue(self.request(self.t, "me")["approved"])

    def test_only_exact_current_draft_can_be_submitted(self):
        self.request(self.t, self.draft, dict(self.fields, version=0), method="PUT")
        self.request(
            self.t, self.draft, dict(self.fields, version=0), 409, method="PUT"
        )
        for payload in [
            self.fields,
            dict(self.fields, draft_version=0),
            dict(self.fields, name="Changement tardif", draft_version=1),
        ]:
            self.request(self.t, "tutors/applications", payload, 409)
        self.assertEqual(self.request(self.t, self.draft)["version"], 1)
        self.request(self.t, "tutors/applications", dict(self.fields, draft_version=1))
        self.assertEqual(self.request(self.t, self.draft)["version"], 0)
        self.assertFalse(self.request(self.t, "me")["approved"])
        inbox = self.request(self.connect(2, "verifier"), "admin/applications")
        self.assertIn(self.fields["bio"], str(inbox))
        planned = dict(self.filters, start=self.start.isoformat())
        self.assertEqual(self.request(self.p, "searches", planned)["items"], [])

    def test_public_profile_is_minimal_and_limited_to_selected_session(self):
        Account.objects.filter(name="Awa K.").update(name="Awa Koné")
        search = self.request(self.p, "searches", self.filters)
        card = search["items"][0]
        path = f"searches/{search['id']}/profile?offer={card['id']}"
        for stranger in [self.other, self.connect(0, "parent")]:
            self.request(stranger, path, status=404)
        self.request(self.t, path, status=403)
        profile = self.request(self.p, path)
        self.assertEqual(
            set(profile),
            {"offer", "tutor", "name", "bio", "language", "badges", "offers"},
        )
        self.assertEqual(profile["name"], "Awa K.")
        self.assertEqual(card["name"], profile["name"])
        for marker in [
            "Koné",
            "+225",
            "calendar",
            "instructions",
            self.child["nickname"],
            self.filters["home"],
        ]:
            self.assertNotIn(marker, str([profile, card]))
        self.assertTrue(profile["badges"])
        for badge in profile["badges"]:
            self.assertTrue(badge["label"] and badge["scope"])
            self.assertIn("simul", badge["scope"].lower())
        selected = next(o for o in profile["offers"] if o["id"] == card["id"])
        self.assertEqual(selected["subject"], self.filters["subject"])
        self.assertIn({"duration": 90, "total": 5000}, selected["prices"])
        self.reserve(planned=True)
        self.assertEqual(self.request(self.p, "bookings")[0]["tutor"], "Awa K.")
        self.act(self.p, "block", reason="Demande de protection")
        blocked = self.request(self.p, "bookings")[0]
        self.assertNotIn("Koné", str(blocked))
        self.request(self.p, path, status=404)

    def test_offer_preview_is_not_a_publication(self):
        before = self.request(self.t, "me/offers")
        payload = dict(
            subject=self.filters["subject"],
            grade="3e",
            area="Cocody",
            hourly=3001,
            travel=600,
            radius=2000,
            durations=[60, 90],
        )
        path = "me/offers/preview"
        self.request(self.p, path, payload, 403)
        self.request(self.t, path, dict(payload, radius=0), 422)
        preview = self.request(self.t, path, payload)
        self.assertFalse(preview["published"])
        self.assertEqual(preview["radius"], 2000)
        self.assertIn({"duration": 90, "total": 5102}, preview["prices"])
        self.assertEqual(self.request(self.t, "me/offers"), before)
        quote = self.request(self.p, "quotes", self.quote_data(planned=True))
        self.assertEqual(quote["price"]["total"], 5000)

    def send_message(self):
        self.reserve(planned=True)
        self.support = self.connect(3, "support")
        self.thread = self.path + "/messages"
        self.body = "Une précision privée sur la séance"
        self.reason = "Motif confidentiel du destinataire"
        self.decision = "Décision adressée seulement à l’auteur"
        self.appeal = "Précision confidentielle de l’auteur"
        self.act(self.t, "message", text=self.body)
        sent = self.request(self.t, self.thread)[0]
        self.assertIsNone(sent["read"])
        received = self.request(self.p, self.thread)[0]
        self.assertEqual(received["text"], self.body)
        self.assertTrue(self.request(self.t, self.thread)[0]["read"])
        self.report = dict(reason=self.reason, version=received["version"])
        self.report_path = f"messages/{received['id']}/report"
        self.message_id = received["id"]

    def hide_message(self):
        self.send_message()
        case = self.request(self.p, self.report_path, self.report)
        self.assertEqual(case["state"], "Signalé")
        self.case_path = "admin/messages/" + case["id"]
        self.appeal_path = f"messages/{case['id']}/appeal"
        self.hide = dict(version=case["version"], hide=True, decision=self.decision)
        hidden = self.request(self.support, self.case_path, self.hide)
        self.assertEqual(hidden["state"], "Masqué")
        self.appeal_data = dict(reason=self.appeal, version=hidden["version"])

    def test_recipient_report_immediately_hides_text_and_protects_reason(self):
        self.send_message()
        self.request(self.other, self.report_path, self.report, 404)
        self.request(self.other, self.thread, status=404)
        self.request(self.p, self.report_path, dict(self.report, reason=" "), 422)
        self.request(self.p, self.report_path, self.report)
        self.request(self.p, self.report_path, self.report, 409)
        for user in [self.t, self.p]:
            row = self.request(user, self.thread)[0]
            self.assertTrue(row["hidden"])
            self.assertEqual(row["text"], "")
            self.assertNotIn(self.reason, str(row))
        self.request(self.connect(7, "admin"), "admin/messages", status=403)
        rows = self.request(self.support, "admin/messages")
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["text"], self.body)
        self.assertEqual(rows[0]["reason"], self.reason)
        for marker in [
            self.child["nickname"],
            self.goal,
            self.filters["home"],
            "instructions",
        ]:
            self.assertNotIn(marker, str(rows))

    def test_message_appeal_restores_only_after_staff_decision(self):
        self.hide_message()
        self.request(self.support, self.case_path, self.hide, 409)
        appeal = self.request(self.t, self.appeal_path, self.appeal_data)
        self.assertEqual(appeal["state"], "Réexamen")
        recipient = self.request(self.p, self.thread)
        for marker in [self.body, self.appeal, self.decision]:
            self.assertNotIn(marker, str(recipient))
        final = self.request(
            self.support,
            self.case_path,
            dict(version=appeal["version"], hide=False, decision=self.decision),
        )
        self.assertEqual(final["state"], "Rétabli")
        self.request(
            self.t,
            self.appeal_path,
            dict(self.appeal_data, version=final["version"]),
            409,
        )
        self.assertEqual(self.request(self.p, self.thread)[0]["text"], self.body)
        audit = self.request(self.connect(7, "admin"), "admin/audit")
        for marker in [self.body, self.reason, self.appeal, self.decision]:
            self.assertNotIn(marker, str(audit))
            self.assertFalse(Event.objects.filter(action__contains=marker).exists())

    def test_block_cannot_be_bypassed_using_message_appeal(self):
        self.hide_message()
        self.act(
            self.p, "block", message_id=self.message_id, reason="Contact à suspendre"
        )
        cases = self.request(self.t, "messages/cases")
        self.assertEqual(len(cases), 1)
        self.assertEqual(set(cases[0]), {"id", "state", "version", "decision"})
        self.assertEqual(self.request(self.p, "messages/cases"), [])
        self.request(self.p, self.appeal_path, self.appeal_data, 404)
        appeal = self.request(self.t, self.appeal_path, self.appeal_data)
        restored = self.request(
            self.support,
            self.case_path,
            dict(version=appeal["version"], hide=False, decision=self.decision),
        )
        self.assertEqual(restored["state"], "Rétabli")
        self.request(self.p, self.report_path, self.report, 403)
        for user in [self.p, self.t]:
            self.request(user, self.thread, status=403)
            self.request(
                user,
                self.thread,
                dict(text="Nouvel envoi", version=Booking.objects.get().version),
                409,
            )
        self.assertEqual(Message.objects.count(), 1)
        self.assertEqual(Booking.objects.get().state, "En revue")
