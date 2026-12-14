"""Recette F43. Une copie ne doit jamais permettre de reconstituer un autre compte."""

from datetime import timedelta
from unittest.mock import patch

from django.core.cache import cache
from django.test import TransactionTestCase, override_settings

from . import test_supervision as baseline
from .common import now, seal
from .models import (
    Account,
    Booking,
    Document,
    Event,
    Message,
    PrivacyRequest,
    Session,
    VerifiedEmail,
)


@override_settings(
    CACHES={
        "default": {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "privacy-download",
        }
    }
)
class PersonalExportTests(TransactionTestCase):
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    quote_data = baseline.Supervision.quote_data
    reserve = baseline.Supervision.reserve

    def setUp(self):
        cache.clear()
        baseline.Supervision.setUp(self)
        self.support = self.connect(3, "support")
        self.challenge = "me/privacy/challenge"
        self.owner = Account.objects.get(name="Mariam K.")

    def open_case(self, user, kind="export"):
        self.original = self.request(user, self.challenge, dict(kind=kind))["localCode"]
        case = self.request(user, "me/privacy", dict(kind=kind, code=self.original))
        self.path = f"me/privacy/{case['id']}/export"
        self.admin = "admin/privacy/" + case["id"]
        self.params = dict(kind="export", request_id=case["id"])

    def respond(self):
        self.request(
            self.support,
            self.admin,
            dict(
                state="Réponse transmise",
                decision="Réponse privée du support",
                version=1,
            ),
        )

    def download(self, user):
        proof = self.request(user, self.challenge, self.params)
        return self.request(user, self.path, dict(code=proof["localCode"]))

    def test_case_must_belong_to_user_and_be_complete(self):
        self.open_case(self.p)
        self.request(self.p, self.challenge, self.params, 409)
        self.request(self.p, self.path, dict(code=self.original), 409)
        self.respond()
        self.request(self.p, self.path, dict(code=self.original), 422)
        for outsider in [self.other, self.t, self.support]:
            self.request(outsider, self.challenge, self.params, 404)
            self.request(outsider, self.path, dict(code=self.original), 404)
        self.open_case(self.p, "fermeture")
        self.respond()
        self.request(self.p, self.challenge, self.params, 404)
        self.request(self.p, self.path, dict(code=self.original), 404)

    def test_proof_is_single_use_and_session_bound(self):
        self.open_case(self.p)
        self.respond()
        token = self.request(self.p, self.challenge, self.params)["localCode"]
        self.request(self.connect(0, "parent"), self.path, dict(code=token), 422)
        self.request(self.p, self.path, dict(code=token))
        self.request(self.p, self.path, dict(code=token), 422)
        events = Event.objects.filter(action="Copie des données personnelles générée")
        self.assertEqual(events.count(), 1)
        self.assertEqual(events.get().actor_id, self.owner.pk)

    def test_phone_change_expiration_and_revocation(self):
        self.open_case(self.p)
        self.respond()
        proof = self.request(self.p, self.challenge, self.params)
        Account.objects.filter(pk=self.owner.pk).update(phone="+2250700000088")
        self.request(self.p, self.path, dict(code=proof["localCode"]), 422)
        proof = self.request(self.p, self.challenge, self.params)
        with patch("time.time", return_value=now().timestamp() + 301):
            self.request(self.p, self.path, dict(code=proof["localCode"]), 422)
        Session.objects.filter(owner=self.owner).update(
            expires=now() - timedelta(seconds=1)
        )
        self.request(self.p, self.path, dict(code=proof["localCode"]), 401)

    def test_private_data_is_scoped_for_both_participants(self):
        self.reserve(planned=True)
        b = Booking.objects.get()
        Booking.objects.filter(pk=b.pk).update(
            pin="PIN_SECRET", meeting="POINT_SECRET", report={"note": "BILAN_SECRET"}
        )
        Message.objects.create(booking=b, sender=b.tutor, text="MESSAGE_SECRET")
        Document.objects.create(owner=b.tutor, kind="Identité", data=b"PDF_SECRET")
        address = VerifiedEmail.objects.create(
            owner=self.owner, address=seal("mariam@example.invalid"), verified_at=now()
        )
        self.request(self.p, "consents", dict(purpose="marketing", granted=False))
        self.open_case(self.p)
        self.respond()
        parent = self.download(self.p)
        self.assertEqual(parent["account"]["email"], "mariam@example.invalid")
        self.assertEqual(parent["consents"][0]["granted"], False)
        self.assertEqual(parent["learners"][0]["nickname"], "Koffi")
        self.assertEqual(parent["addresses"][0]["area"], "Cocody")
        self.assertFalse(parent["documents"])
        self.assertFalse(parent["offers"])
        self.assertEqual(parent["bookings"][0]["role"], "parent")
        self.assertNotIn(b.tutor.phone, str(parent))
        self.assertNotIn(b.tutor.name, str(parent))
        self.open_case(self.t)
        self.respond()
        tutor = self.download(self.t)
        self.assertEqual(tutor["bookings"][0]["role"], "teacher")
        self.assertEqual(tutor["documents"][0]["kind"], "Identité")
        self.assertTrue(tutor["offers"])
        self.assertFalse(tutor["learners"])
        self.assertFalse(tutor["addresses"])
        for marker in [
            "Koffi",
            self.owner.phone,
            self.owner.name,
            "mariam@example.invalid",
        ]:
            self.assertNotIn(marker, str(tutor))
        for output in (parent, tutor):
            self.assertEqual(output["schema"], "minprof.personal.v1")
            self.assertEqual(output["bookings"][0]["total_xof"], 5000)
            for marker in [
                "_SECRET",
                self.goal,
                address.address,
                "Réponse privée du support",
                "Portail bleu",
                str(b.pk),
                str(b.tutor_id),
                str(self.owner.pk),
                "digest",
                "localCode",
                "session_id",
                "request_id",
            ]:
                self.assertNotIn(marker, str(output))

    def test_sms_gateway_mode_never_echoes_the_download_code(self):
        self.open_case(self.p)
        self.respond()
        with (
            patch("core.sms.simulated", return_value=False),
            patch("core.sms.send") as send,
            patch("core.sms.secrets.randbelow", return_value=456789),
        ):
            proof = self.request(self.p, self.challenge, self.params)
            self.assertEqual(proof, {"delivery": "sms"})
            self.assertEqual(send.call_args.args[0], self.owner.phone)
            self.assertIn("456789", send.call_args.args[1])
            self.request(self.p, self.path, {"code": "456789"})

    def test_attempt_limit_prevents_further_download(self):
        self.open_case(self.p)
        self.respond()
        token = self.request(self.p, self.challenge, self.params)["localCode"]
        for _ in range(5):
            self.request(self.p, self.path, {"code": "incorrect"}, 422)
        self.request(self.p, self.path, {"code": token}, 429)
        self.assertFalse(
            Event.objects.filter(
                action="Copie des données personnelles générée"
            ).exists()
        )

    def test_code_for_another_request_is_rejected(self):
        self.open_case(self.p)
        self.respond()
        proof = self.request(self.p, self.challenge, self.params)
        old_path = self.path
        self.open_case(self.p)
        self.respond()
        self.assertEqual(PrivacyRequest.objects.count(), 2)
        self.request(self.p, self.path, dict(code=proof["localCode"]), 422)
        self.request(self.p, old_path, dict(code=proof["localCode"]))
