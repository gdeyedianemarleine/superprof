from django.test import TransactionTestCase
from django.utils import timezone
from . import test_supervision as base
from .models import Booking, SchoolRecord, Block


class SchoolTests(TransactionTestCase):
    setUp = base.Supervision.setUp
    request = base.Supervision.request
    connect = base.Supervision.connect
    reserve = base.Supervision.reserve
    quote_data = base.Supervision.quote_data
    act = base.Supervision.act
    finish = base.Supervision.finish

    def note(self, token, score, **changes):
        return (
            dict(
                token=token * 40,
                day=timezone.localdate().isoformat(),
                score=score,
                scale=20,
                weight=1,
                subject=self.filters["subject"],
                comment="Exercice du jour",
                kind="Devoir",
            )
            | changes
        )

    def test_P177_P180_P192_normalize_weight_absence_and_replay(self):
        route = "school/learners/" + self.child["id"]
        for body in [
            self.note("a", 10),
            self.note("b", 8, scale=10, weight=2),
            self.note("c", None),
        ]:
            self.request(self.p, route, body)
            self.request(self.p, route, body)
        self.request(self.p, route, self.note("a", 4), 409)
        page = self.request(self.p, route + "?period=month")
        self.assertEqual(len(page["grades"]), 3)
        self.assertEqual(page["stats"][0]["average"], 14)
        self.assertEqual(page["stats"][0]["change"], 6)
        self.assertNotIn("Exercice du jour", SchoolRecord.objects.first().payload)
        self.request(self.p, route, self.note("d", 0))
        self.assertTrue(self.request(self.p, route)["stats"][0]["decline"])

    def test_P191_private_report(self):
        from io import BytesIO
        from base64 import b64decode
        from pypdf import PdfReader

        route = "school/learners/" + self.child["id"]
        dl = route + "?export=pdf"
        self.request(self.p, dl, None, 422)
        self.request(self.p, route, self.note("f", 12))
        self.request(self.p, route, self.note("e", None))
        self.request(self.other, dl, None, 404)
        self.request(self.t, dl, None, 403)
        self.request(self.p, dl + "&export=pdf", None, 422)
        result = self.request(self.p, dl)
        reader = PdfReader(BytesIO(b64decode(result["content"])))
        text = reader.pages[0].extract_text()
        self.assertIn("12.0 / 20", text)
        self.assertIn("Absence", text)
        self.assertNotIn("Exercice du jour", text)
        self.assertNotIn(str(self.child["id"]), text)

    def test_P176_P194_isolation(self):
        route = "school/learners/" + self.child["id"]
        for body in (None, self.note("a", 10)):
            self.request(self.other, route, body, 404)
            self.request(self.t, route, body, 403)
        for invalid in [
            dict(score=True),
            dict(weight=0),
            dict(score=21),
            dict(kind=""),
            dict(day="203"),
            dict(source="teacher"),
            dict(scale=-2),
        ]:
            self.request(self.p, route, self.note("a", 10) | invalid, 422)
        self.request(self.p, route + "?period=bad", status=422)
        self.assertFalse(SchoolRecord.objects.exists())

    def test_R101_R125_versioned_addendum_preserves_original(self):
        self.finish(False)
        Booking.objects.update(
            start=timezone.now()
        )  # Évite le changement de date du créneau simulé.
        b = Booking.objects.get()
        family = "school/learners/" + str(b.child_id)
        tutor = "school/lessons/" + str(b.pk)
        self.request(self.p, family, self.note("a", 10))
        self.request(
            self.t,
            f"bookings/{b.pk}/assessment",
            dict(version=b.version, score=18, scale=20, comment="Bon travail"),
        )
        data = dict(token="d" * 40, revision=1, comment="Correction du bilan")
        self.request(self.p, tutor, data, 403)
        self.request(self.connect(5, "teacher"), tutor, data, 404)
        self.request(self.t, tutor, data)
        self.request(self.t, tutor, data)
        self.request(self.t, tutor, data | dict(token="e" * 40), 409)
        page = self.request(self.p, family)
        self.assertEqual({g["source"] for g in page["grades"]}, {"parent", "teacher"})
        self.assertEqual(len(page["reports"][0]["additions"]), 1)
        self.assertEqual(Booking.objects.get().report, b.report)
        self.assertEqual(len(self.request(self.t, tutor)["grades"]), 1)
        Block.objects.create(owner=b.tutor, target=b.quote.parent)
        self.request(self.t, tutor, status=403)
        self.assertEqual(self.request(self.p, family)["reports"], [])

    def test_csv_private_separate_atomic_and_deduplicated(self):
        route = "school/learners/" + self.child["id"]
        day = timezone.localdate().isoformat()
        csv = "date;matiere;type;note;bareme;coefficient;appreciation\n"
        csv += f"{day};Physique-chimie;Devoir;8,5;10;2;Bien"
        self.request(self.p, route, dict(csv=csv + "\nligne invalide"), 422)
        self.assertFalse(SchoolRecord.objects.exists())
        self.request(self.other, route, dict(csv=csv), 404)
        for _ in range(2):
            self.request(self.p, route, dict(csv=csv))
        self.request(self.p, route, self.note("d", 10))
        page = self.request(self.p, route)
        self.assertEqual(len(page["grades"]), 2)
        self.assertEqual(
            {s["source"]: s["average"] for s in page["stats"]},
            {"import": 17, "parent": 10},
        )
