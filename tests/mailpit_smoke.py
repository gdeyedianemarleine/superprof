"""Lancer avec manage.py shell. Échange SMTP local, transaction SQL annulée."""

import json
import re
import os
from urllib.request import build_opener, ProxyHandler
from uuid import uuid4
from unittest.mock import patch
from django.db import transaction
from core.models import Account
from core.tests import api
from core.urls import login
from django.test import Client


def test_mailpit():
    client = Client()
    address = uuid4().hex + "@example.test"
    opener = build_opener(ProxyHandler({}))

    def read(path):
        with opener.open("http://127.0.0.1:18025/api/v1/" + path, timeout=5) as stream:
            return json.load(stream)

    with transaction.atomic(), patch.dict(
        os.environ,
        MINPROF_SMTP_HOST="127.0.0.1",
        MINPROF_SMTP_SECURITY="local",
        MINPROF_SMTP_PORT="11025",
        MINPROF_SMTP_USER="",
        MINPROF_SMTP_PASSWORD="",
    ):
        account = Account.objects.create(phone="test-" + uuid4().hex, roles=["parent"])
        client.cookies["minprof"] = login(account, "parent")["token"]
        issued = api(client, "me/email/challenge", dict(email=address))
        assert set(issued) == {"id", "expires"}
        message = next(
            m for m in read("messages")["messages"] if m["To"][0]["Address"] == address
        )
        content = read("message/" + message["ID"])["Text"]
        code = re.search(r"\b[0-9]{6}\b", content)[0]
        proof = dict(id=issued["id"], code=code)
        status = api(client, "me/email/verify", proof)
        assert status["local"] and status["email"] == address
        api(client, "me/email/verify", proof, 422)
        assert api(client, "me/email", method="delete")["email"] is None
        transaction.set_rollback(True)
    print("Mailpit SMTP local, confirmation, rejet du rejeu et retrait OK")


test_mailpit()
