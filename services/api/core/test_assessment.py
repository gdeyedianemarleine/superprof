"""F54. Les comparaisons doivent respecter à la fois le barème et le périmètre de lecture."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from uuid import uuid4

from django.db import connections
from django.test import TransactionTestCase

from . import test_supervision as baseline
from .models import Account, Block, Booking, Child, Event, Offer, Quote, Receipt


class AssessmentTests(TransactionTestCase):
    setUp = baseline.Supervision.setUp
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    quote_data = baseline.Supervision.quote_data
    reserve = baseline.Supervision.reserve
    act = baseline.Supervision.act
    finish = baseline.Supervision.finish

    def form(self, b, **changes):
        return (
            dict(
                version=b.version,
                score=14.25,
                scale=20,
                comment="Conversion des unités acquise",
            )
            | changes
        )

    def endpoint(self, b):
        return f"bookings/{b.pk}/assessment"

    def test_one_confidential_assessment_per_completed_booking(self):
        self.finish(False)
        b = Booking.objects.get()
        url = self.endpoint(b)
        teacher = self.request(self.t, url)
        self.assertTrue(teacher["can_record"])
        self.assertIsNone(teacher["current"])
        self.assertEqual(teacher["history"], [])
        body = self.form(b)
        self.request(self.p, url, body, 403)
        self.request(self.t, url, dict(body, version=b.version - 1), 409)
        key = str(uuid4())
        receipt = self.request(self.t, url, body, key=key)
        self.assertEqual(receipt, dict(version=b.version + 1, recorded=True))
        self.assertEqual(Receipt.objects.get(key=key).result, receipt)
        self.assertEqual(self.request(self.t, url, body, key=key), receipt)
        self.request(self.t, url, dict(body, version=b.version + 1), 409)
        for viewer in [self.t, self.p]:
            page = self.request(viewer, url)
            self.assertFalse(page["can_record"])
            self.assertEqual(page["history"], [page["current"]])
            self.assertEqual(page["current"]["comment"], body["comment"])
            for path in ["alerts", "bookings"]:
                self.assertNotIn(body["comment"], str(self.request(viewer, path)))
        self.assertFalse(
            Event.objects.filter(action__contains=body["comment"]).exists()
        )
        self.assertNotIn(body["comment"], str(self.request(self.other, "bookings")))

    def test_pending_and_unrelated_bookings_are_private(self):
        self.reserve()
        b = Booking.objects.get()
        url = self.endpoint(b)
        self.request(self.t, url, self.form(b), 409)
        self.request(self.p, url, status=409)
        for actor in [
            self.other,
            self.connect(5, "teacher"),
            self.connect(3, "support"),
        ]:
            self.request(actor, url, status=404)
            self.request(actor, url, self.form(b), 404)
        self.assertFalse(Booking.objects.get().assessment)

    def test_simultaneous_assessments_do_not_overwrite_each_other(self):
        self.finish(False)
        booking = Booking.objects.get()
        path = self.endpoint(booking)
        sessions = [self.t, self.connect(1, "teacher")]
        barrier = Barrier(2, timeout=15)

        def submit(index):
            try:
                score = (12.5, 17)[index]
                payload = self.form(booking, score=score)
                barrier.wait()
                response = sessions[index].post(
                    "/api/v1/" + path,
                    payload,
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                    HTTP_IDEMPOTENCY_KEY=str(uuid4()),
                )
                return response.status_code, score
            finally:
                connections.close_all()

        with ThreadPoolExecutor(2) as pool:
            results = sorted(pool.map(submit, range(2)))
        self.assertEqual([code for code, _ in results], [200, 409])
        page = self.request(self.p, path)
        self.assertEqual(page["version"], booking.version + 1)
        self.assertEqual([r["score"] for r in page["history"]], [results[0][1]])

    def test_invalid_scale_score_comment_or_extra_fields(self):
        self.finish(False)
        b = Booking.objects.get()
        url = self.endpoint(b)
        for invalid in [
            dict(version=True),
            dict(score=True),
            dict(score="14"),
            dict(score=-1),
            dict(score=12.345),
            dict(score=20.1),
            dict(scale=10),
            dict(scale=20.0),
            dict(scale=0),
            dict(scale=25),
            dict(comment=" "),
            dict(comment="a" * 401),
            dict(comment="Me joindre au 07 00 00 00 00"),
            dict(child=self.child["id"]),
        ]:
            with self.subTest(invalid=invalid):
                self.request(self.t, url, self.form(b, **invalid), 422)
        b.refresh_from_db()
        self.assertEqual(b.assessment, {})
        self.request(self.t, url, self.form(b, score=0, scale=10))
        self.assertEqual(self.request(self.p, url)["current"]["score"], 0)

    def past(self, source, days, score, scale=20, tutor=None, child=None, subject=None):
        tutor = tutor or source.tutor
        subject = subject or self.filters["subject"]
        offer = Offer.objects.get(tutor=tutor, subject__title=subject)
        q = source.quote
        start = source.start - timedelta(days=days)
        quote = Quote.objects.create(
            parent=q.parent,
            home=q.home,
            offer=offer,
            origin=uuid4(),
            filters=dict(q.filters, subject=subject),
            price=q.price,
            start=start,
            expires=start,
        )
        return Booking.objects.create(
            tutor=tutor,
            child=child or source.child,
            quote=quote,
            start=start,
            deadline=start,
            state="Terminée",
            closed=start + timedelta(minutes=90),
            assessment=dict(score=score, scale=scale, comment=f"Observation {days}"),
        )

    def test_comparison_only_uses_visible_same_subject_child_and_scale(self):
        self.finish(False)
        last = Booking.objects.get()
        another = Account.objects.get(name="Jean M.")
        sibling = Child.objects.create(
            owner=last.quote.parent, nickname="Aya", grade="3e"
        )
        first = self.past(last, 6, 11.1)
        self.past(last, 5, 20, child=sibling)
        self.past(last, 4, 16, subject="Mathématiques")
        second = self.past(last, 3, 14.5, tutor=another)
        self.past(last, 2, 8, scale=10)
        self.past(last, 1, 90, scale=100)
        self.request(self.t, self.endpoint(last), self.form(last, score=12.1))
        parent = self.request(self.p, self.endpoint(first))
        self.assertEqual(parent["current"]["score"], 11.1)
        self.assertEqual(
            [x["score"] for x in parent["history"]], [11.1, 14.5, 8, 90, 12.1]
        )
        self.assertEqual(
            [x["delta"] for x in parent["history"]], [None, 3.4, None, None, -2.4]
        )
        teacher = self.request(self.t, self.endpoint(last))
        self.assertEqual(teacher["current"]["delta"], 1)
        self.assertNotIn("Observation 3", str(teacher))
        self.assertEqual(
            set(teacher["current"]), {"date", "score", "scale", "comment", "delta"}
        )
        for marker in [
            str(another.pk),
            str(last.pk),
            str(last.child_id),
            another.name,
            sibling.nickname,
            self.goal,
        ]:
            self.assertNotIn(marker, str([teacher, parent]))
        Block.objects.create(owner=last.quote.parent, target=another)
        self.request(self.connect(5, "teacher"), self.endpoint(second), status=403)
        self.assertEqual(
            self.request(self.p, self.endpoint(last))["history"], teacher["history"]
        )

    def test_block_invalidates_access_even_to_old_results(self):
        self.finish(False)
        b = Booking.objects.get()
        body = self.form(b)
        url = self.endpoint(b)
        key = str(uuid4())
        receipt = self.request(self.t, url, body, key=key)
        self.act(self.p, "block", reason="Ne plus échanger")
        self.request(self.t, url, status=403)
        self.request(self.p, url, status=403)
        self.request(self.t, url, self.form(Booking.objects.get()), 403)
        self.assertEqual(self.request(self.t, url, body, key=key), receipt)
        self.assertNotIn(body["comment"], str(receipt))
