from unittest.mock import patch

from django.conf import settings
from django.test import TransactionTestCase

from . import tests
from .account_records import ROOT
from .common import audit, now
from .models import Account, Booking, Child, Document, Event, Offer, Session


class AccountRecordTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.admin = tests.login(7, "admin")
        self.support = tests.login(3, "support")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.lesson = Booking.objects.get()
        self.target = self.lesson.tutor
        self.parent = self.lesson.quote.parent
        self.path = f"{ROOT}/{self.target.pk}/open"
        self.data = dict(role="teacher", reason="support", section="profile", page=1)

    def test_admin_only_scope(self):
        for client in [self.p, self.teacher, self.support]:
            tests.api(client, ROOT, status=403)
            tests.api(client, self.path, self.data, status=403)
        for query in (
            "page=0",
            "role=admin",
            "role=teacher&role=teacher",
            "q=abc",
            "phone=1",
        ):
            tests.api(self.admin, ROOT + "?" + query, status=422)
        for patch in (
            dict(reason="texte privé"),
            dict(page=True),
            dict(extra=1),
            dict(section="contact"),
        ):
            tests.api(self.admin, self.path, self.data | patch, status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, self.path, self.data, status=403)
        self.assertFalse(
            Event.objects.filter(action__startswith="Consultation dossier ·").exists()
        )

    def test_constrained_search_and_profile(self):
        url = ROOT + "?role=teacher&q=" + self.target.pk.hex[:12]
        listing = tests.api(self.admin, url)
        self.assertEqual(listing["total"], 1)
        self.assertEqual(set(listing["items"][0]), {"id", "active", "created"})
        Offer.objects.filter(tutor=self.target).update(grade="0700000000")
        profile = tests.api(self.admin, self.path, self.data)
        self.assertEqual(profile["validation"], "Validée")
        self.assertGreater(profile["total"], 0)
        self.assertEqual(profile["offers"][0]["grade"], "Coordonnées masquées")
        self.assertNotIn(self.target.phone, str(profile))
        self.assertNotIn(self.target.name, str(profile))
        Account.objects.filter(pk=self.target.pk).update(fixture=True)
        self.assertEqual(tests.api(self.admin, url)["total"], 0)
        tests.api(self.admin, self.path, self.data, status=404)

    def test_family_and_services_are_private(self):
        url = f"{ROOT}/{self.parent.pk}/open"
        tests.api(self.admin, url, self.data, status=404)
        data = self.data | dict(role="parent")
        Child.objects.filter(owner=self.parent).update(nickname="PRIVÉ")
        profile = tests.api(self.admin, url, data)
        self.assertEqual(
            profile["children"], Child.objects.filter(owner=self.parent).count()
        )
        self.assertGreater(profile["children"], 0)
        self.assertNotIn("PRIVÉ", str(profile))
        self.assertEqual(profile["offers"], [])
        body = data | dict(section="services")
        rows = tests.api(self.admin, url, body)
        self.assertEqual(len(rows["services"]), 1)
        self.assertEqual(set(rows["services"][0]), {"state", "subject", "start"})
        Account.objects.filter(pk=self.target.pk).update(fixture=True)
        self.assertEqual(tests.api(self.admin, url, body)["total"], 0)

    def test_allowed_changes_and_audit(self):
        audit(self.target, "Agenda mis à jour", self.target)
        audit(self.target, "Information très privée", self.target)
        answer = tests.api(
            self.admin, self.path, self.data | dict(section="changes", reason="audit")
        )
        self.assertIn("Disponibilités modifiées", str(answer))
        self.assertNotIn("très privée", str(answer))
        log = tests.api(self.admin, "admin/audit")
        self.assertIn("Dossier · Modifications · Contrôle interne", str(log["items"]))

    def test_teacher_diploma_and_week_exclude_sensitive_details(self):
        Account.objects.filter(pk=self.target.pk).update(
            calendar={
                "0": [[480, 540], [660, 690]],
                "3": [[600, 630]],
                "5": [],
                "2031-08-20": [[0, 1440]],
            }
        )
        diploma = Document.objects.create(
            owner=self.target, kind="Diplôme", data=b"Confidentiel"
        )
        reviewer = Account.objects.get(roles=["verifier"])
        audit(reviewer, "Justificatif validé", diploma)
        profile = tests.api(self.admin, self.path, self.data)
        self.assertEqual(profile["diploma"], "verified")
        self.assertEqual((profile["weeklyDays"], profile["weeklyMinutes"]), (2, 120))
        for secret in ("2031-08-20", "Confidentiel", str(diploma.pk), "smsVerified"):
            self.assertNotIn(secret, str(profile))
        Document.objects.create(owner=self.target, kind="Diplôme", data=b"Remplacement")
        profile = tests.api(self.admin, self.path, self.data)
        self.assertEqual(profile["diploma"], "submitted")

    def test_small_sectors_hidden_and_distinct_approved_tutors_required(self):
        initial = tests.api(self.admin, self.path, self.data)
        self.assertEqual(initial["communes"], [])
        self.assertEqual(initial["minimumTeachers"], 5)
        offer = Offer.objects.filter(tutor=self.target).first()
        for i in range(2):
            tutor = Account.objects.create(
                phone=f"+225010000000{i}", roles=["teacher"], approved=i == 0
            )
            Offer.objects.create(
                tutor=tutor,
                subject=offer.subject,
                area=offer.area,
                grade=offer.grade,
                hourly=offer.hourly,
                travel=offer.travel,
                radius=offer.radius,
                durations=offer.durations,
            )
        self.assertEqual(tests.api(self.admin, self.path, self.data)["communes"], [])
        tutor.approved = True
        tutor.save(update_fields=["approved"])
        profile = tests.api(self.admin, self.path, self.data)
        self.assertEqual(profile["communes"], [settings.CITY.communes[offer.area]])
        self.assertNotIn(tutor.phone, str(profile))

    def test_sms_only_reports_live_parent_session_without_contact(self):
        path = f"{ROOT}/{self.parent.pk}/open"
        body = self.data | dict(role="parent")
        profile = tests.api(self.admin, path, body)
        self.assertTrue(profile["smsVerified"])
        self.assertNotIn(self.parent.phone, str(profile))
        for key in ("communes", "diploma", "weeklyDays", "weeklyMinutes"):
            self.assertNotIn(key, profile)
        sessions = Session.objects.filter(owner=self.parent)
        sessions.update(sms_verified=False)
        self.assertFalse(tests.api(self.admin, path, body)["smsVerified"])
        sessions.update(sms_verified=True, expires=now())
        self.assertFalse(tests.api(self.admin, path, body)["smsVerified"])
