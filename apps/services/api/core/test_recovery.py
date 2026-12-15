from uuid import uuid4
from django.core.cache import cache
from django.test import Client, TransactionTestCase
from .tests import api
from .common import digest, now, mins
from .models import Account, Session


class PhoneChangeTests(TransactionTestCase):
    def setUp(self):
        self.owner = Account.objects.create(phone="+2250100000001", roles=["teacher"])
        token = uuid4().hex
        self.session = Session.objects.create(
            owner=self.owner,
            role="teacher",
            digest=digest(token),
            expires=now() + mins(60),
        )
        self.client = Client()
        self.client.cookies["minprof"] = token
        self.number = "05 00 00 00 02"
        cache.delete("phone-target:" + digest("+2250500000002"))

    def challenge(self):
        raw = api(self.client, "me/phone/challenge", {"phone": self.number})
        return {k: raw[k] for k in ("id", "oldCode", "newCode")}

    def test_expired_and_replaced(self):
        first = self.challenge()
        second = self.challenge()
        api(self.client, "me/phone", first, 422)
        cache.delete("phone:" + str(self.session.pk))
        api(self.client, "me/phone", second, 422)
        self.owner.refresh_from_db()
        self.assertEqual(self.owner.phone, "+2250100000001")

    def test_limit_is_per_challenge(self):
        data = self.challenge()
        bad = dict(data, newCode="invalid")
        for _ in range(5):
            api(self.client, "me/phone", bad, 422)
        api(self.client, "me/phone", data, 429)
        self.assertEqual(api(self.client, "me/phone", self.challenge())["revoked"], 0)
        self.owner.refresh_from_db()
        self.assertEqual(self.owner.phone, "+2250500000002")

    def test_invalid_phone_and_conflict(self):
        for value in ("+2250200000000", "0100000001", "0700", ""):
            api(self.client, "me/phone/challenge", dict(phone=value), 422)
        data = self.challenge()
        Account.objects.create(phone="+2250500000002")
        self.assertEqual(
            api(self.client, "me/phone", data, 409)["message"], "Numéro indisponible."
        )
