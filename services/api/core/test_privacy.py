from django.core.management import call_command
from django.test import TransactionTestCase
from .tests import api, login
from .models import PrivacyRequest, Home, Account, Presence, Document
from .common import open_box
import base64


class Rights(TransactionTestCase):
    def setUp(self):
        call_command("demo")
        self.p = login(0, "parent")
        self.q = login(4, "parent")

    def test_sessions(self):
        other = login(0, "parent")
        sessions = api(self.p, "me/sessions")
        self.assertEqual(len(sessions), 2)
        stale = next(s for s in sessions if not s["current"])
        path = "me/sessions/" + stale["id"]
        api(self.q, path, {}, 404, method="delete")
        api(self.p, path, {}, method="delete")
        api(other, "me", status=401)
        self.assertEqual(
            self.p.get(
                "/api/v1/bookings",
                HTTP_X_MINPROF="1",
                HTTP_X_MINPROF_SESSION=stale["id"],
            ).status_code,
            401,
        )
        self.assertEqual(len(api(self.p, "me/sessions")), 1)

    def test_privacy(self):
        credentials = {"kind": "export"}
        code = api(self.p, "me/privacy/challenge", credentials)["localCode"]
        data = {**credentials, "code": code}
        api(self.q, "me/privacy", data, 422)
        case = api(self.p, "me/privacy", data)
        api(self.p, "me/privacy", data, 422)
        self.assertFalse(api(self.q, "me/privacy")["requests"])
        api(self.p, "admin/privacy", status=403)
        support = login(3, "support")
        record = api(support, "admin/privacy")[0]
        self.assertNotIn("owner", record)
        path = "admin/privacy/" + case["id"]
        update = dict(state="En cours", decision="Demande prise en charge", version=1)
        api(support, path, update)
        api(support, path, update, 409)
        self.assertEqual(api(self.p, "me/privacy")["requests"][0]["state"], "En cours")
        self.assertEqual(PrivacyRequest.objects.count(), 1)

    def test_landmark(self):
        d = dict(
            label="Autre", area="Cocody", confirmed=True, instructions="Près du portail"
        )
        api(self.p, "addresses", dict(d, landmark="angre-place"), 422)
        api(self.p, "addresses", dict(d, lat=5.01, lon=-3.99), 422)
        api(self.p, "addresses", dict(d, lat=5.35, lon=-3.99))
        h = api(self.p, "addresses", dict(d, landmark="cocody-marche"))
        self.assertIn("Marché", open_box(Home.objects.get(pk=h["id"]).instructions))
        self.assertNotIn("portail", str(api(self.p, "addresses")))

    def test_replaced_pdf(self):
        t = login(1, "teacher")
        teacher = Account.objects.get(name="Awa K.")
        previous = teacher.version
        old = Document.objects.create(owner=teacher, kind="Identité", data=b"obsolete")
        api(
            t,
            "documents",
            dict(kind="Identité", data=base64.b64encode(b"%PDF-fictif").decode()),
        )
        teacher.refresh_from_db()
        api(login(2, "verifier"), f"documents/{old.pk}", status=409)
        self.assertFalse(teacher.approved)
        self.assertFalse(Presence.objects.filter(tutor=teacher).exists())
        api(
            login(2, "verifier"),
            f"admin/applications/{teacher.pk}/decision",
            dict(approve=True, checked=True, reason="Validé", version=previous),
            409,
        )
