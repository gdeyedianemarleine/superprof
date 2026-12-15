from django.test import TransactionTestCase

from . import tests
from .common import now, mins
from .models import Account, Booking, Event, Message, MessageModeration
from .message_cases import assign_pending
from .tasks import cleanup


class MessageCasesTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.path = self.reserve()
        self.chat = self.path + "/messages"
        self.support = tests.login(3, "support")
        tests.api(self.teacher, self.chat, dict(version=1, text="Premier texte"))
        self.message = Message.objects.get()
        self.report_path = f"messages/{self.message.pk}/report"
        tests.api(self.p, self.chat, dict(version=2, text="Autre message privé"))

    def report(self):
        response = tests.api(
            self.p, self.report_path, dict(version=1, reason="Signalement privé")
        )
        self.admin_path = f"admin/messages/{response['id']}"
        self.appeal_path = f"messages/{response['id']}/appeal"
        self.assertEqual(response["state"], "Signalé")
        self.assertEqual(response["decision"], "")

    def decide(self, hide, version=1, status=200):
        return tests.api(
            self.support,
            self.admin_path,
            dict(version=version, hide=hide, decision=f"Justification {version}"),
            status,
        )

    def test_private_targeted_report(self):
        self.report()
        thread = tests.api(self.p, self.chat)
        self.assertEqual(thread[0]["text"], "")
        self.assertTrue(thread[0]["hidden"])
        self.assertIsNone(thread[0]["read"])
        self.assertEqual(thread[1]["text"], "Autre message privé")
        cases = tests.api(self.support, "admin/messages")
        self.assertEqual(len(cases), 1)
        self.assertEqual(
            set(cases[0]),
            {"id", "version", "state", "decision", "text", "reason", "appeal"},
        )
        self.assertEqual(cases[0]["text"], "Premier texte")
        self.assertNotIn("Autre message privé", str(cases))
        self.decide(True)
        self.assertNotIn("Justification", str(tests.api(self.p, self.chat)))
        self.assertNotIn("Signalement privé", str(tests.api(self.teacher, self.chat)))
        tests.api(self.teacher, self.appeal_path, dict(version=2, reason="Motif privé"))
        self.assertTrue(Message.objects.get(pk=self.message.pk).hidden)
        self.assertEqual(self.decide(False, 3)["state"], "Rétabli")
        restored = tests.api(self.p, self.chat)[0]
        self.assertEqual(restored["text"], "Premier texte")
        self.assertIsNotNone(restored["read"])
        self.assertNotIn("Motif privé", str(restored))
        self.assertNotIn(
            "Premier texte", str(list(Event.objects.values_list("action", flat=True)))
        )

    def test_permissions_and_conflicts(self):
        report = dict(version=1, reason="Motif")
        for actor in (self.teacher, self.other):
            tests.api(actor, self.report_path, report, 404)
        tests.api(self.support, self.report_path, report, 403)
        tests.api(self.p, self.report_path, report | dict(version=8), 409)
        self.report()
        tests.api(self.p, self.report_path, report, 409)
        tests.api(self.teacher, "admin/messages", status=403)
        self.decide("true", status=422)
        self.decide(True)
        self.decide(False, status=409)
        tests.api(self.p, self.appeal_path, dict(version=2, reason="Motif"), 404)
        tests.api(self.teacher, self.appeal_path, dict(version=2, reason="Motif"))
        self.assertEqual(self.decide(True, 3)["state"], "Masquage confirmé")
        tests.api(
            self.teacher, self.appeal_path, dict(version=4, reason="Autre motif"), 409
        )
        self.assertEqual(tests.api(self.teacher, self.chat)[0]["text"], "")

    def test_no_contact_after_block_but_author_can_appeal(self):
        self.report()
        self.decide(True)
        tests.api(
            self.p,
            self.path + "/actions",
            dict(action="block", version=3, reason="Sécurité"),
        )
        self.assertEqual(tests.api(self.p, "messages/cases"), [])
        item = tests.api(self.teacher, "messages/cases")[0]
        self.assertEqual(set(item), {"id", "state", "version", "decision"})
        tests.api(
            self.teacher,
            self.appeal_path,
            dict(version=2, reason="Demande de réexamen"),
        )
        self.decide(False, 3)
        tests.api(self.teacher, self.chat, status=403)
        tests.api(self.p, self.chat, status=403)
        tests.api(self.teacher, self.chat, dict(version=4, text="Autre"), 409)
        self.assertEqual(
            tests.api(self.teacher, "messages/cases")[0]["state"], "Rétabli"
        )

    def test_quarantine_and_retention(self):
        Account.objects.filter(roles=["support"]).update(active=False)
        self.report()
        self.assertTrue(Message.objects.get(pk=self.message.pk).hidden)
        self.assertIsNone(MessageModeration.objects.get().agent_id)
        Booking.objects.update(closed=now() - mins(91 * 1440), state="Terminée")
        cleanup()
        self.assertEqual(Message.objects.get().pk, self.message.pk)
        Account.objects.filter(roles=["support"]).update(active=True)
        self.assertEqual(assign_pending(), 1)
        self.assertEqual(assign_pending(), 0)
        self.decide(False, 2)
        cleanup()
        self.assertFalse(Message.objects.exists())

    def test_only_assigned_agent(self):
        self.report()
        other = Account.objects.create(
            fixture=True, roles=["support"], phone="+2250100000059"
        )
        MessageModeration.objects.update(agent=other)
        self.assertEqual(tests.api(self.support, "admin/messages"), [])
        self.decide(False, status=404)
