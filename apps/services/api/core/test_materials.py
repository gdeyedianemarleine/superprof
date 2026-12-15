"""F55. Contrôles HTTP d'une fiche réservée à une séance."""

from unittest.mock import patch

from django.test import TransactionTestCase

from . import test_supervision as base
from .material_models import Material
from .models import Block, Booking, Event, Receipt


class Materials(TransactionTestCase):
    request = base.Supervision.request
    connect = base.Supervision.connect
    reserve = base.Supervision.reserve
    quote_data = base.Supervision.quote_data
    act = base.Supervision.act

    def setUp(self):
        base.Supervision.setUp(self)
        self.reserve(planned=True)
        self.b = Booking.objects.get()
        self.route = f"materials/{self.b.pk}"
        self.data = dict(
            title="Changements d’état",
            text="Écrire la définition de la fusion.\nExercice 2",
        )

    def confirm(self):
        self.act(self.t, "accept", arrivalConfirmed=True)

    def upload(self):
        self.confirm()
        result = self.request(self.t, self.route, self.data)
        self.item = "materials/" + result["id"]
        self.access = self.item + "/access"
        self.download = self.item + "/download"
        return result

    def grant(self):
        session = self.p.cookies["minprof"].value
        response = self.request(self.p, self.access, {})
        self.assertEqual(set(response), {"access_token", "expires"})
        self.assertEqual(self.p.cookies["minprof"].value, session)
        return dict(token=response["access_token"])

    def test_visibility_minimization_and_one_read(self):
        self.request(self.p, self.route, status=409)
        self.request(self.t, self.route, self.data, 409)
        item = self.upload()
        self.assertEqual(item, self.request(self.t, self.route, self.data))
        self.request(self.p, self.route, self.data, 403)
        material = Material.objects.get()
        self.assertNotIn(self.data["title"], material.title)
        self.assertNotIn(self.data["text"], material.body)
        for viewer in (self.p, self.t):
            result = self.request(viewer, self.route)
            self.assertEqual(result["can_upload"], viewer == self.t)
            (row,) = result["items"]
            self.assertEqual(set(row), {"id", "created", "size", "title"})
            self.assertEqual(row["title"], self.data["title"])
            self.assertEqual(row["size"], len(self.data["text"].encode()))
            for path in ("bookings", "alerts"):
                self.assertNotIn(self.data["title"], str(self.request(viewer, path)))
        grant = self.grant()
        self.request(self.t, self.download, grant, 403)
        self.request(self.connect(0, "parent"), self.download, grant, 403)
        received = self.request(self.p, self.download, grant)
        self.assertEqual(
            received, dict(text=self.data["text"], filename=f"fiche-{material.pk}.txt")
        )
        self.request(self.p, self.download, grant, 403)
        self.assertFalse(
            Receipt.objects.filter(result__has_key="access_token").exists()
        )
        self.assertFalse(
            Event.objects.filter(action__contains=self.data["title"]).exists()
        )

    def test_withdrawal_and_expiry(self):
        self.upload()
        with patch("core.materials.TTL", 0):
            expired = self.grant()
        self.request(self.p, self.download, expired, 403)
        grant = self.grant()
        self.request(self.p, self.item + "/remove", status=403, method="DELETE")
        self.request(self.t, self.item + "/remove", method="DELETE")
        self.request(self.p, self.download, grant, 404)
        self.assertFalse(Material.objects.exists())

    def test_blocking_and_role_separation(self):
        self.upload()
        grant = self.grant()
        for actor in (
            self.other,
            self.connect(5, "teacher"),
            self.connect(7, "admin"),
            self.connect(3, "support"),
        ):
            self.request(actor, self.route, status=404)
            self.request(actor, self.access, {}, 404)
            self.request(actor, self.download, grant, 404)
        Block.objects.create(owner=self.b.tutor, target=self.b.quote.parent)
        self.request(self.p, self.route, status=403)
        self.request(self.t, self.route, status=403)
        self.request(self.p, self.download, grant, 403)

    def test_format_contact_and_byte_limit(self):
        self.confirm()
        for values in [
            dict(text="%PDF-1.4"),
            dict(text="a\x00b"),
            dict(text="<!doctype html>"),
            dict(text="<script>alert(0)</script>"),
            dict(text="é" * 16385),
            dict(text="Téléphone 07 10 20 30 40"),
            dict(title="contact@example.org"),
            dict(text="\u202eabc"),
            dict(text=""),
            dict(text=4),
            dict(title="x" * 81),
            dict(filename="secret.txt"),
            dict(text="https://example.org"),
        ]:
            self.request(self.t, self.route, self.data | values, 422)
        self.assertFalse(Material.objects.exists())
        self.request(self.t, self.route, self.data | dict(text="é" * 16384))
        self.assertEqual(Material.objects.get().size, 32768)

    def test_quota_and_cancel(self):
        first = self.upload()
        for n in range(4):
            self.request(self.t, self.route, self.data | dict(title=f"Exercice {n}"))
        self.assertFalse(self.request(self.t, self.route)["can_upload"])
        self.assertEqual(self.request(self.t, self.route, self.data), first)
        self.request(self.t, self.route, self.data | dict(title="Fiche en trop"), 409)
        grant = self.grant()
        self.act(self.p, "cancel", reason="Empêchement")
        self.request(self.p, self.download, grant, 409)
        self.request(self.t, self.route, status=409)
