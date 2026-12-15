from datetime import timedelta
from django.core.management import call_command
from django.test import TestCase, override_settings
from .tests import api, login
from .models import Account, Block, Child, GuardianGrant, Session
from .common import now
from .guardians import ROOT, ACCEPT


@override_settings(
    CACHES={"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
)
class GuardianTests(TestCase):
    def setUp(self):
        call_command("demo")
        self.parent = login(0, "parent")
        self.recipient = login(4, "parent")
        self.teacher = login(1, "teacher")
        Account.objects.update(fixture=False)
        Session.objects.update(sms_verified=True)
        self.child = api(self.parent, ROOT)["children"][0]
        self.guest = Account.objects.get(phone="+2250700000004")
        self.body = dict(child=self.child["id"], phone=self.guest.phone)

    def test_scope_and_revocation(self):
        api(self.teacher, ROOT, status=403)
        data = api(self.parent, ROOT, self.body)
        path = ROOT + "/" + data["id"]
        self.assertNotIn(data["code"], str(GuardianGrant.objects.get().__dict__))
        api(self.parent, ROOT, self.body, 409)
        api(self.recipient, path, status=404)
        api(self.parent, ACCEPT, dict(code=data["code"]), 404)
        api(self.recipient, ACCEPT, dict(code=data["code"]))
        api(self.recipient, ACCEPT, dict(code=data["code"]), 404)
        self.assertNotIn(
            self.child["nickname"], str(api(self.recipient, ROOT)["items"])
        )
        self.assertEqual(
            set(api(self.recipient, path)), {"completed", "assessed", "updated"}
        )
        api(self.recipient, "school/learners/" + self.child["id"], status=404)
        api(self.recipient, path, dict(action="edit"), 422)
        api(self.parent, path, dict(action="revoke"))
        api(self.recipient, path, status=404)
        api(self.parent, ROOT, self.body)

    def test_expiry_and_block(self):
        data = api(self.parent, ROOT, self.body)
        GuardianGrant.objects.update(expires=now() - timedelta(hours=1))
        api(self.recipient, ACCEPT, dict(code=data["code"]), 404)
        new = api(self.parent, ROOT, self.body)
        api(self.recipient, ACCEPT, dict(code=new["code"]))
        Block.objects.create(
            owner=Child.objects.get(pk=self.body["child"]).owner, target=self.guest
        )
        api(self.recipient, ROOT + "/" + new["id"], status=404)
        self.assertEqual(api(self.recipient, ROOT)["items"], [])
        Session.objects.update(sms_verified=False)
        api(self.parent, ROOT, status=403)
