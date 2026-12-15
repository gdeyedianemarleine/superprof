"""F40 et F42. Garanties de continuité et de confidentialité."""

from datetime import timedelta
from urllib.parse import urlencode
from uuid import uuid4

from django.test import TransactionTestCase
from django.utils import timezone

from . import tests
from .common import audit, now
from .models import Account, Booking, Event, Offer, Subject


class OperationsTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    search = tests.Pilot.search

    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.subject = Subject.objects.get(title=self.filters["subject"])
        self.path = f"admin/subjects/{self.subject.id}"

    def test_disable_keeps_booked_lessons_and_excludes_new_offers(self):
        booking = self.reserve()
        offer_ids = set(
            Offer.objects.filter(subject=self.subject).values_list("id", flat=True)
        )
        response = tests.api(self.admin, self.path, dict(active=False, version=1))
        self.assertEqual(response["version"], 2)
        self.assertFalse(response["active"])
        self.assertNotIn(self.subject.title, tests.api(self.p, "me")["subjects"])
        tests.api(self.p, "searches", self.filters, 422)
        offer = dict(
            subject=self.subject.title,
            area="Cocody",
            grade="4e",
            radius=2000,
            hourly=3000,
            travel=500,
            durations=[90],
        )
        tests.api(self.teacher, "me/offers", offer, 404, method="put")
        tests.api(
            self.teacher,
            booking + "/actions",
            dict(action="accept", version=1, arrivalConfirmed=True),
        )
        summary = tests.api(self.p, "bookings")[0]
        self.assertEqual(summary["state"], "Confirmée")
        self.assertEqual(summary["price"]["total"], 5000)
        self.assertEqual(summary["subject"], self.subject.title)
        self.assertEqual(
            set(
                Offer.objects.filter(subject=self.subject).values_list("id", flat=True)
            ),
            offer_ids,
        )
        tests.api(self.admin, self.path, dict(active=True, version=2))
        self.assertEqual(Booking.objects.count(), 1)
        self.assertTrue(self.search()["items"])

    def test_permissions_validation_and_conflict(self):
        change = dict(active=False, version=1)
        for user in (
            self.p,
            self.teacher,
            tests.login(2, "verifier"),
            tests.login(3, "support"),
        ):
            tests.api(user, "admin/subjects", status=403)
            tests.api(user, self.path, change, 403)
            tests.api(user, "admin/audit", status=403)
        tests.api(self.admin, self.path, change | dict(active=0), 422)
        tests.api(self.admin, self.path, change | dict(version=True), 422)
        tests.api(self.admin, self.path, change)
        tests.api(self.admin, self.path, dict(active=True, version=1), 409)
        self.assertEqual(Event.objects.filter(action="Matière désactivée").count(), 1)
        subjects = tests.api(self.admin, "admin/subjects")
        self.assertFalse(
            next(s["active"] for s in subjects if s["id"] == str(self.subject.pk))
        )

    def test_filtered_journal_scrubs_untrusted_content(self):
        agent = Account.objects.get(roles=["admin"])
        verifier = Account.objects.get(roles=["verifier"])
        agent.name = "SECRET CONFIDENTIEL"
        agent.save()
        audit(agent, agent.name, self.subject)
        audit(agent, "Consultation CV", self.subject)
        audit(agent, "Export pilotage pdf", self.subject)
        audit(agent, "Validation", self.subject)
        audit(verifier, "Validation", self.subject)
        stale = Event.objects.create(
            actor=agent, action="Validation", resource=self.subject.pk
        )
        Event.objects.filter(pk=stale.pk).update(created=now() - timedelta(days=2))
        unfiltered = tests.api(self.admin, "admin/audit")
        labels = {row["operation"] for row in unfiltered["items"]}
        self.assertIn("Consultation d’un CV", labels)
        self.assertIn("Export du pilotage en PDF", labels)
        self.assertNotIn("SECRET", str(unfiltered))
        self.assertNotIn(agent.phone, str(unfiltered))
        self.assertNotIn(str(self.subject.pk), str(unfiltered))
        query = urlencode(
            dict(
                agent=agent.id,
                date=timezone.localdate().isoformat(),
                operation="Validation d’un profil",
            )
        )
        rows = tests.api(self.admin, "admin/audit?" + query)["items"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(set(rows[0]), {"operation", "agent", "created"})
        for invalid in ("date=2027-02-30", "operation=inconnu", f"agent={uuid4()}"):
            tests.api(self.admin, "admin/audit?" + invalid, status=422)
