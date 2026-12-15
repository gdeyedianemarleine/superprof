from datetime import timedelta
from unittest.mock import patch
from django.core.management import call_command
from django.test import TestCase, override_settings
from .tests import api, login
from .models import Account, Session, Enrollment
from .common import now
from .plans import ADMIN, MINE


@override_settings(
    CACHES={"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
)
class PlansTests(TestCase):
    def setUp(self):
        call_command("demo")
        self.parent = login(0, "parent")
        self.other = login(4, "parent")
        self.admin = login(7, "admin")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.enterContext(patch("core.sms.gateway_configured", return_value=True))
        self.terms = dict(
            name="Soutien",
            tier="Premium",
            days=30,
            trial=7,
            price=5000,
            hours=10,
            children=2,
            discount=25,
            coupon="REDUC",
            sponsor="",
            published=True,
        )
        self.plan = api(self.admin, ADMIN, self.terms)
        self.order = dict(plan=self.plan["id"], mode="trial", coupon="", version=1)

    def test_trial_and_revision(self):
        item = api(self.parent, MINE, self.order)
        cancel = MINE + "/" + item["id"] + "/cancel"
        api(self.other, cancel, dict(version=1), 404)
        api(self.parent, cancel, dict(version=1))
        api(self.parent, MINE, self.order, 409)
        path = ADMIN + "/" + self.plan["id"]
        data = dict(self.terms, price=8000, version=1)
        api(self.admin, path, data, method="put")
        api(self.admin, path, data, 409, method="put")
        api(self.other, MINE, self.order, 409)
        api(self.parent, MINE, dict(self.order, version=2), 409)
        self.assertEqual(Enrollment.objects.get().revision.terms["price"], 5000)

    def test_no_grant(self):
        api(self.parent, ADMIN, status=403)
        api(self.parent, MINE, dict(self.order, mode="free"), 422)
        self.assertNotIn("REDUC", str(api(self.parent, MINE)))
        api(self.parent, MINE, dict(self.order, mode="quote", coupon="wrong"), 422)
        api(self.parent, MINE, dict(self.order, mode="quote", coupon="reduc"))
        row = api(self.parent, MINE)["history"][0]
        self.assertEqual(row["quote"], 3750)
        self.assertEqual(row["state"], "Devis sans accès")
        self.assertEqual(
            api(self.admin, ADMIN)["stats"], dict(trial=0, free=0, quotes=1)
        )

    def test_free_renewal(self):
        free = dict(self.terms, tier="Gratuit", price=0, trial=0, discount=0, coupon="")
        api(self.admin, ADMIN, dict(free, days=0), 422)
        api(self.admin, ADMIN, dict(self.terms, coupon=None), 422)
        plan = api(self.admin, ADMIN, free)
        data = dict(self.order, mode="free", plan=plan["id"])
        api(self.parent, MINE, data)
        api(self.parent, MINE, data, 409)
        Enrollment.objects.update(expires=now() - timedelta(days=1))
        self.assertEqual(api(self.parent, MINE)["history"][0]["state"], "Expiré")
        api(self.parent, MINE, data)
