"""R178, R179, P093 et P202. Contrôle des réponses aux avis vérifiés."""

from django.test import TransactionTestCase

from . import tests
from .common import now
from .models import Account, Block, Booking, Event
from .permission_models import StaffRestrictions
from .reply_models import ReviewReply
from .review_replies import MINE, QUEUE, assign_pending


class Replies(TransactionTestCase):
    reserve = tests.Pilot.reserve
    search = tests.Pilot.search

    def setUp(self):
        tests.Pilot.setUp(self)
        self.support = tests.login(3, "support")
        self.path = self.reserve()
        self.booking = Booking.objects.get()
        self.post = f"reviews/{self.booking.pk}/reply"
        self.draft = dict(text="Merci pour votre confiance.", version=1)
        self.decision = dict(version=1, publish=True, reason="")
        Booking.objects.update(
            state="Terminée", closed=now(), rating=4, review="Bon cours"
        )

    def submit(self):
        self.assertEqual(
            tests.api(self.teacher, self.post, self.draft)["state"], "pending"
        )
        return QUEUE + "/" + str(ReviewReply.objects.get().pk)

    def test_private_until_approved_and_hidden_after_report(self):
        route = self.submit()
        self.assertEqual(tests.api(self.teacher, MINE)["items"][0]["state"], "pending")
        self.assertEqual(tests.api(self.p, MINE)["items"][0]["state"], "none")
        self.assertNotIn(self.draft["text"], str(self.search()))
        self.assertNotIn(self.draft["text"], str(tests.api(self.p, MINE)))
        case = tests.api(self.support, QUEUE)["items"][0]
        self.assertEqual(case["text"], self.draft["text"])
        self.assertNotIn(self.booking.quote.parent.phone, str(case))
        tests.api(self.support, route, self.decision | dict(version=2), 409)
        tests.api(self.support, route, self.decision)
        self.assertEqual(
            tests.api(self.p, MINE)["items"][0]["text"], self.draft["text"]
        )
        public = self.search()["items"][0]["reviews"][0]
        self.assertEqual(public["reply"], self.draft["text"])
        self.assertEqual(set(public), {"rating", "review", "reply"})
        tests.api(self.support, route, self.decision, 404)
        tests.api(self.teacher, self.post, self.draft, 409)
        self.assertEqual(Event.objects.filter(action="Réponse à votre avis").count(), 1)
        tests.api(
            self.teacher,
            f"reviews/{self.booking.pk}/report",
            dict(version=1, reason="À relire"),
        )
        self.assertEqual(tests.api(self.teacher, MINE)["items"], [])
        self.assertNotIn(self.draft["text"], str(self.search()))

    def test_no_contact_and_rejection_is_private(self):
        for text in (
            "",
            "Écrire à moi@example.org",
            "07 11 22 33 44",
            "rue 12",
            "x" * 401,
        ):
            tests.api(self.teacher, self.post, self.draft | dict(text=text), 422)
        tests.api(self.teacher, self.post, self.draft | dict(version=3), 409)
        route = self.submit()
        tests.api(self.support, route, self.decision | dict(publish=False), 422)
        tests.api(
            self.support,
            route,
            dict(version=1, publish=False, reason="Confidentialité"),
        )
        self.assertEqual(
            tests.api(self.teacher, MINE)["items"][0]["reason"], "Confidentialité"
        )
        self.assertNotIn("Confidentialité", str(tests.api(self.p, MINE)))
        self.assertNotIn(self.draft["text"], str(self.search()))
        self.assertEqual(tests.api(self.support, QUEUE)["items"], [])

    def test_role_scope_and_blocks(self):
        tests.api(self.teacher, QUEUE, status=403)
        tests.api(self.p, self.post, self.draft, 403)
        tests.api(tests.login(5, "teacher"), self.post, self.draft, 404)
        tests.api(self.teacher, MINE + "?page=1&page=2", status=422)
        self.assertEqual(tests.api(self.other, MINE)["items"], [])
        Booking.objects.update(state="En revue")
        tests.api(self.teacher, self.post, self.draft, 404)
        Booking.objects.update(state="Terminée")
        route = self.submit()
        Block.objects.create(owner=self.booking.tutor, target=self.booking.quote.parent)
        tests.api(self.support, route, self.decision, 404)
        self.assertEqual(tests.api(self.teacher, MINE)["items"], [])
        self.assertEqual(tests.api(self.support, QUEUE)["items"], [])

    def test_reassignment_and_restricted_agent(self):
        Account.objects.filter(roles=["support"]).update(active=False)
        route = self.submit()
        self.assertIsNone(ReviewReply.objects.get().agent_id)
        Account.objects.filter(roles=["support"]).update(active=True)
        self.assertEqual(assign_pending(), 1)
        self.assertEqual(assign_pending(), 0)
        case = ReviewReply.objects.get()
        StaffRestrictions.objects.create(owner=case.agent, denied=["reviews"])
        tests.api(self.support, QUEUE, status=403)
        tests.api(self.support, route, self.decision | dict(version=case.version), 403)
        self.assertNotIn(self.draft["text"], str(self.search()))
