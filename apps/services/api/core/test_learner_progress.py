from datetime import timedelta
from uuid import uuid4

from django.test import TransactionTestCase

from . import tests
from .common import now
from .learner_progress import ROOT
from .lessons import learner_ref
from .models import Account, Block, Booking, Child, Event, Quote, Session
from .public_text import MASKED


class LearnerProgressTests(TransactionTestCase):
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)
        self.reserve()
        self.b = Booking.objects.select_related("quote", "child").get()
        self.path = f"{ROOT}/{self.b.pk}"
        Account.objects.filter(pk__in=[self.b.quote.parent_id, self.b.tutor_id]).update(
            fixture=False
        )
        Session.objects.filter(owner_id=self.b.tutor_id).update(sms_verified=True)
        self.stamp = (now().replace(day=1) - timedelta(days=1)).replace(day=3)
        self.b.start = self.stamp
        self.b.state = "Terminée"
        self.b.closed = self.stamp
        self.b.observation = "avec_indice"
        self.b.report = {
            "acquis": "Conversions",
            "difficultés": "Fractions",
            "suite": "Revoir les masses",
        }
        self.b.assessment = dict(score=7, scale=10, comment="privé")
        self.b.save()

    def duplicate(self, days=1, child=None):
        q = Quote.objects.get(pk=self.b.quote_id)
        q.pk = uuid4()
        q.save()
        return Booking.objects.create(
            quote=q,
            tutor=self.b.tutor,
            child=child or self.b.child,
            state="Terminée",
            start=self.stamp + timedelta(days=days),
            deadline=self.stamp,
            closed=self.stamp + timedelta(days=days),
            report=self.b.report,
            assessment=dict(score=16, scale=20),
        )

    def test_group_and_comparable_scales(self):
        b = self.duplicate()
        self.duplicate(-10)
        data = tests.api(self.teacher, ROOT)
        self.assertEqual(len(data["items"]), 1)
        self.assertEqual(
            data["items"][0]["learner_ref"], learner_ref(b, "teacher", False)
        )
        record = tests.api(self.teacher, self.path)
        self.assertEqual(record["month"], self.stamp.strftime("%Y-%m"))
        item = record["subjects"][0]
        self.assertEqual(
            (item["average"], item["change"], item["sessions"]), (15, 2, 2)
        )
        self.assertEqual(item["minutes"], 180)
        self.assertEqual(item["observations"][1]["autonomy"], "avec_indice")
        self.assertNotIn("privé", str(record))
        self.assertNotIn(str(self.b.child_id), str(record))
        self.assertNotIn(self.b.quote.parent.phone, str(record))
        self.assertTrue(
            Event.objects.filter(
                resource=self.b.pk, action="Consultation du bilan mensuel de l’élève"
            ).exists()
        )

    def test_block_and_permissions(self):
        tests.api(self.p, ROOT, status=403)
        tests.api(self.teacher, ROOT + "?child=1", status=422)
        tests.api(self.teacher, self.path + "?month=2022-01&month=2022-02", status=422)
        tests.api(self.teacher, self.path + "?month=9999-14", status=422)
        other = tests.login(5, "teacher")
        Account.objects.filter(roles=["teacher"]).update(fixture=False, approved=True)
        Session.objects.filter(role="teacher").update(sms_verified=True)
        tests.api(other, self.path, status=404)
        for actor, other_party in [
            (self.b.tutor, self.b.quote.parent),
            (self.b.quote.parent, self.b.tutor),
        ]:
            block = Block.objects.create(owner=actor, target=other_party)
            self.assertEqual(tests.api(self.teacher, ROOT)["items"], [])
            tests.api(self.teacher, self.path, status=404)
            block.delete()
        Account.objects.filter(pk=self.b.tutor_id).update(approved=False)
        tests.api(self.teacher, ROOT, status=403)

    def test_unassigned_revoked_and_no_contact(self):
        for state in ("En attente", "Contre-proposition", "Annulée", "En revue"):
            Booking.objects.update(state=state)
            tests.api(self.teacher, self.path, status=404)
        Booking.objects.update(state="Confirmée")
        Child.objects.filter(pk=self.b.child_id).update(nickname="+2250700000000")
        Quote.objects.update(objective="contact@exemple.ci")
        result = tests.api(self.teacher, self.path)
        self.assertEqual(result["subjects"], [])
        self.assertEqual(result["learner"]["nickname"], MASKED)
        self.assertEqual(result["objective"], MASKED)
        Account.objects.filter(pk=self.b.quote.parent_id).update(active=False)
        tests.api(self.teacher, self.path, status=404)

    def test_siblings_and_pagination(self):
        for _ in range(15):
            child = Child.objects.create(
                owner=self.b.quote.parent, nickname=self.b.child.nickname
            )
            self.duplicate(child=child)
        first = tests.api(self.teacher, ROOT)
        last = tests.api(self.teacher, ROOT + "?page=2")
        self.assertEqual((first["pages"], len(last["items"])), (2, 1))
        self.assertEqual(
            len({x["learner_ref"] for x in first["items"] + last["items"]}), 16
        )
