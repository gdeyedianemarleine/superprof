"""Tests de confidentialité des données historiques et des nouvelles publications."""

from django.test import SimpleTestCase, TransactionTestCase

from . import test_supervision as baseline
from . import test_supervision7 as documents
from .common import Failure
from .models import Account, Booking, Message, Offer
from .public_text import MASKED, clean_public, display_public


class PublicTextTests(SimpleTestCase):
    def test_sensitive_fields_are_rejected_without_echo(self):
        for value in (
            "Téléphone 07 00 00 00 00",
            "Numéro 07\u200b00 00 00 00",
            "Contact +225 (01) 00-00-00-00",
            "Mon numéro ０５.００.００.００.００",
            "Écrire à exemple＠example.invalid",
            "Mon pseudo @exemple",
            "Groupe sur wa.me/123",
            "Cours sur https://example.invalid/chemin",
            "Telegram : exemple",
            "Maison 5.3512, -3.9915",
            "Point 5,345 ; −3,984",
            "Cocody, lot 123",
            "Rue B12, porte 5",
        ):
            with self.subTest(value=value):
                with self.assertRaises(Failure) as exc:
                    clean_public(value)
                self.assertEqual(exc.exception.status, 422)
                self.assertNotIn(value, exc.exception.message)
                self.assertEqual(display_public(value), MASKED)

    def test_lessons_in_french_and_local_languages_stay_legible(self):
        for value in (
            "Français, Baoulé, Dioula et N’ko",
            "CM2, 6e, 3e et Terminale D",
            "BEPC 2026 : 18/20 en maths, 14/20 en français.",
            "Disponible le 12/06/2026 à 17 h pour 90 minutes.",
            "Cours du 12/06/2026 17h00. Me prévenir en cas de retard.",
            "Exercice 3 : 12 + 18 = 30. Prix du cours 5 000 F CFA.",
            "Awa K.",
            "5,25 + 8,10",
        ):
            self.assertEqual(clean_public(value), value)
            self.assertEqual(display_public(value), value)


class PublicTextFlowTests(TransactionTestCase):
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    quote_data = baseline.Supervision.quote_data
    reserve = baseline.Supervision.reserve
    act = baseline.Supervision.act
    setUp = baseline.Supervision.setUp
    upload = documents.Supervision7.upload
    application = documents.Supervision7.application
    prepare_review = documents.Supervision7.prepare_review
    contact = "exemple@example.invalid"

    def test_private_draft_not_published_and_offer_protected(self):
        fields = dict(name="Awa K.", bio="Professeure de sciences", language="Français")
        for field in fields:
            payload = dict(fields, **{field: self.contact})
            self.request(self.t, "tutors/applications", payload, 422)
        draft = dict(fields, bio=self.contact)
        saved = self.request(
            self.t, "me/application-draft", dict(draft, version=0), method="PUT"
        )
        self.request(
            self.t,
            "tutors/applications",
            dict(draft, draft_version=saved["version"]),
            422,
        )
        self.assertTrue(self.request(self.t, "me")["approved"])
        self.assertNotIn(
            self.contact, str(self.request(self.p, "searches", self.filters))
        )
        offer = dict(
            grade="07 00 00 00 00",
            subject=self.filters["subject"],
            area="Cocody",
            hourly=3000,
            travel=500,
            radius=2000,
            durations=[90],
        )
        self.request(self.t, "me/offers/preview", offer, 422)
        self.request(self.t, "me/offers", offer, 422, method="PUT")
        self.assertFalse(Offer.objects.filter(grade=offer["grade"]).exists())

    def test_legacy_profile_is_masked_and_unpublishable(self):
        old = Account.objects.get(name="Awa K.")
        Offer.objects.filter(tutor=old, subject__title="Français").update(
            grade="07 00 00 00 00"
        )
        Account.objects.filter(pk=old.pk).update(
            name="exemple.ci", bio=self.contact, language="Français @exemple"
        )
        search = self.request(self.p, "searches", self.filters)
        card = search["items"][0]
        profile = self.request(
            self.p, f"searches/{search['id']}/profile?offer={card['id']}"
        )
        for result in [card, profile]:
            self.assertEqual(result["name"], "Répétiteur")
            self.assertEqual(result["bio"], MASKED)
            self.assertEqual(result["language"], MASKED)
            self.assertNotIn("exemple", str(result))
            self.assertNotIn("07 00", str(result))
        filtered = self.request(
            self.p, "searches", dict(self.filters, language="Français")
        )
        self.assertEqual(filtered["items"], [])
        Account.objects.filter(pk=old.pk).update(name="Awa K.", language="Français")
        self.prepare_review()
        for field in ["identity", "diploma"]:
            self.request(self.reviewer, "documents/" + self.checks[field])
        self.request(self.reviewer, self.decision_path, self.decision, 422)
        self.assertFalse(self.application()["approved"])
        self.request(
            self.reviewer,
            self.decision_path,
            dict(self.decision, approve=False, reason="Retirez les coordonnées."),
        )

    def test_pre_agreement_chat_protects_both_directions_and_legacy_messages(self):
        self.reserve(planned=True)
        booking = Booking.objects.get()
        path = self.path + "/messages"
        self.request(
            self.p, path, dict(version=booking.version, text=self.contact), 422
        )
        self.act(self.t, "message", 422, text="Numéro 07 00 00 00 00")
        self.assertFalse(Message.objects.exists())
        message = Message.objects.create(
            booking=booking, sender=booking.tutor, text=self.contact
        )
        for actor in [self.p, self.t]:
            row = self.request(actor, path)[0]
            self.assertEqual(row["text"], MASKED)
            self.assertNotIn(self.contact, str(row))
        self.request(
            self.p,
            f"messages/{message.pk}/report",
            dict(version=message.version, reason="Coordonnées"),
        )
        support = self.connect(3, "support")
        self.assertEqual(
            self.request(support, "admin/messages")[0]["text"], self.contact
        )
        self.assertEqual(self.request(self.p, path)[0]["text"], "")
        self.act(self.t, "accept", arrivalConfirmed=True)
        self.act(self.p, "message", 422, text=self.contact)
        self.assertEqual(Message.objects.count(), 1)

    def test_legacy_review_does_not_disclose_coordinates(self):
        self.reserve(planned=True)
        Booking.objects.update(state="Terminée")
        self.act(self.p, "review", 422, rating=5, text=self.contact)
        Booking.objects.update(rating=5, review=self.contact)
        result = self.request(self.p, "searches", self.filters)
        self.assertNotIn(self.contact, str(result))
        self.assertEqual(result["items"][0]["reviews"], [dict(rating=5, review=MASKED)])
        self.assertNotIn(self.contact, str(self.request(self.t, "bookings")))
