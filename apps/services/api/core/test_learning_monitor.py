"""Contrôles d'accès, protection des cellules rares et comparabilité."""

from datetime import UTC, datetime, timedelta
from unittest.mock import patch
from uuid import uuid4

from django.test import TransactionTestCase

from . import tests
from .learning_monitor import ROOT
from .models import Account, Booking, Child, Event, Home, Quote, Session


class LearningMonitorTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.reserve()
        self.template = Booking.objects.select_related("quote__home", "tutor").get()
        Account.objects.filter(pk=self.template.tutor_id).update(fixture=False)
        Account.objects.filter(roles=["admin"]).update(fixture=False)
        Session.objects.filter(role="admin").update(sms_verified=True)
        self.stamp = datetime(2026, 1, 15, tzinfo=UTC)
        self.clock = self.enterContext(
            patch("core.learning_monitor.now", return_value=self.stamp)
        )

    def add(self, i, observation="avec_indice", result="seul", **changes):
        parent, _ = Account.objects.get_or_create(
            phone=f"+22501999999{i:02d}", defaults=dict(roles=["parent"])
        )
        home, _ = Home.objects.get_or_create(
            owner=parent,
            defaults=dict(point=self.template.quote.home.point, confirmed=True),
        )
        child = Child.objects.create(owner=parent, nickname="Nom confidentiel")
        stamp = self.stamp - timedelta(days=30)
        quote = Quote.objects.create(
            parent=parent,
            home=home,
            offer=self.template.quote.offer,
            origin=uuid4(),
            filters={},
            price={},
            start=stamp,
            expires=stamp,
        )
        return Booking.objects.create(
            **(
                dict(
                    quote=quote,
                    tutor=self.template.tutor,
                    child=child,
                    state="Terminée",
                    start=stamp,
                    deadline=stamp,
                    closed=stamp,
                    report={
                        k: "Contenu confidentiel"
                        for k in ("acquis", "difficultés", "devoirs", "suite", "durée")
                    },
                    observation=observation,
                    followup_result=result,
                    followup_at=stamp + timedelta(days=7),
                    followup_recorded=stamp + timedelta(days=8),
                )
                | changes
            )
        )

    def test_access_and_filter(self):
        for client in (self.p, self.teacher, tests.login(3, "support")):
            tests.api(client, ROOT, status=403)
        for query in (
            "?month=2026-01",
            "?month=2024-12",
            "?month=2025-10&month=2025-10",
            "?owner=1",
        ):
            tests.api(self.admin, ROOT + query, status=422)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, ROOT, status=403)
        self.admin.defaults.clear()
        Session.objects.filter(role="admin").update(sms_verified=False)
        tests.api(self.admin, ROOT, status=403)

    def test_small_samples_and_exclusions(self):
        for _ in range(7):
            self.add(0)
        self.add(1, report={})
        self.add(2, state="Annulée")
        self.add(3, closed=self.stamp)
        self.add(4, closed=None)
        demo = self.add(5)
        Account.objects.filter(pk=demo.quote.parent_id).update(fixture=True)
        data = tests.api(self.admin, ROOT)
        for key in ("records", "diagnostics", "progress"):
            self.assertIsNone(data[key])
        self.assertEqual(len(data["months"]), 12)
        self.assertEqual(data["months"][-1], "2025-01")
        for i in range(6, 10):
            self.add(i)
        self.assertEqual(
            tests.api(self.admin, ROOT)["records"],
            dict(reports=11, learners=11, families=5),
        )

    def test_rare_cell_hides_series_and_no_text(self):
        for i in range(5):
            self.add(i)
        self.add(6, "seul", "seul")
        data = tests.api(self.admin, ROOT)
        self.assertEqual(data["month"], "2025-12")
        self.assertEqual(data["records"]["learners"], 6)
        self.assertIsNone(data["diagnostics"])
        self.assertIsNone(data["progress"])
        self.assertNotIn("confidentiel", str(data))
        self.assertNotIn(str(self.template.tutor_id), str(data))
        self.assertTrue(
            Event.objects.filter(
                action="Consultation des statistiques pédagogiques"
            ).exists()
        )

    def test_fixed_followup_window(self):
        for i in range(5):
            self.add(i)
            self.add(i, "seul", "seul")
            self.add(i, "seul", "avec_indice")
            self.add(i, followup_recorded=self.stamp)
        data = tests.api(self.admin, ROOT)
        self.assertEqual(
            data["progress"], dict(higher=5, stable=5, lower=5, unpaired=5)
        )
        self.assertEqual(data["diagnostics"]["independent"], 10)
        self.clock.return_value = datetime(2026, 1, 7, tzinfo=UTC)
        waiting = tests.api(self.admin, ROOT)
        self.assertFalse(waiting["progressReady"])
        self.assertIsNone(waiting["progress"])
        self.assertIsNone(tests.api(self.admin, ROOT + "?month=2025-11")["records"])
