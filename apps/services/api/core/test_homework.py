from datetime import timedelta
from django.test import TransactionTestCase
from django.utils import timezone
from . import test_supervision as base
from .models import Booking, Block, HomeworkRevision


class HomeworkTests(TransactionTestCase):
    request = base.Supervision.request
    connect = base.Supervision.connect
    reserve = base.Supervision.reserve
    quote_data = base.Supervision.quote_data
    act = base.Supervision.act
    finish = base.Supervision.finish

    def setUp(self):
        base.Supervision.setUp(self)
        self.finish(False)
        self.b = Booking.objects.get()
        self.route = "me/homework/" + str(self.b.pk)
        self.assign = dict(
            version=0,
            action="assign",
            due=timezone.localdate().isoformat(),
            text="Justifier le changement de phase",
        )

    def test_R105_R106_R107_P168_P186(self):
        def items(actor, filter):
            return self.request(actor, "me/homework?filter=" + filter)["items"]

        self.assertEqual(len(items(self.t, "available")), 1)
        self.assertFalse(items(self.p, "all"))
        self.request(self.t, self.route, self.assign)
        self.request(self.t, self.route, self.assign, 409)
        self.request(
            self.t, self.route, dict(self.assign, version=1, text="Relire le chapitre")
        )
        self.assertNotIn("Relire", HomeworkRevision.objects.get(version=2).payload)
        self.assertEqual(items(self.p, "pending")[0]["exercise"], "Relire le chapitre")
        self.assertFalse(items(self.p, "late"))
        HomeworkRevision.objects.filter(version=2).update(
            due=timezone.localdate() - timedelta(days=1)
        )
        self.assertTrue(items(self.p, "late")[0]["late"])
        self.request(self.p, self.route, dict(version=2, action="done", text="Terminé"))
        self.assertTrue(items(self.t, "done")[0]["submittedLate"])
        self.request(self.t, self.route, dict(self.assign, version=3), 409)
        self.request(
            self.t, self.route, dict(version=3, action="correct", text="Très bien")
        )
        self.assertEqual(items(self.p, "corrected")[0]["feedback"], "Très bien")
        self.assertEqual(HomeworkRevision.objects.count(), 4)
        self.assertEqual(Booking.objects.get().report, self.b.report)

    def test_permissions_and_invalid_input(self):
        self.request(self.p, self.route, self.assign, 403)
        self.request(self.connect(5, "teacher"), self.route, self.assign, 404)
        self.request(self.t, self.route, dict(self.assign, due="hier"), 422)
        self.request(self.t, self.route, dict(self.assign, text="0700000000"), 422)
        self.request(self.t, self.route, self.assign)
        done = dict(version=1, action="done", text="")
        self.request(self.other, self.route, done, 404)
        self.request(self.t, self.route, done, 403)
        self.request(self.t, self.route, dict(done, action="correct", text="Avis"), 409)
        self.request(self.p, "me/homework?filter=available", status=403)
        Block.objects.create(owner=self.b.tutor, target=self.b.quote.parent)
        self.request(self.p, self.route, done, 404)
        for actor in [self.t, self.p]:
            self.assertFalse(self.request(actor, "me/homework")["items"])
