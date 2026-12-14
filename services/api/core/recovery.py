"""Changement de numéro par double vérification."""

import re
import secrets
import uuid

from django.core.cache import cache
from django.db import transaction

from . import sms
from .common import audit, digest, limit, mins, now, open_box, require, seal
from .models import Account, Session

ROUTES = {"me/phone/challenge": "POST", "me/phone": "POST"}


def normalize(phone):
    phone = re.sub(r"[ .-]", "", phone)
    if len(phone) == 10:
        phone = "+225" + phone
    require(re.fullmatch(r"\+2250[157][0-9]{8}", phone), "Numéro ivoirien invalide.")
    return phone


def handle(r, route, identifier, s, data):
    owner = Account.objects.select_for_update().get(pk=s.owner_id)
    require(
        owner.active
        and not owner.fixture
        and s.role in ("parent", "teacher")
        and set(owner.roles) <= {"parent", "teacher"},
        "Changement indisponible sur ce compte.",
        403,
    )
    require(
        Session.objects.filter(pk=s.pk, expires__gt=now()).exists(),
        "Reconnectez-vous.",
        401,
    )
    key = f"phone:{s.pk}"
    local = sms.simulated()
    if route.endswith("/challenge"):
        phone = normalize(data["phone"])
        require(phone != owner.phone, "Saisissez un autre numéro.")
        limit(f"phone-start:{owner.pk}", 4, 600)
        limit("phone-target:" + digest(phone), 4, 600)
        require(
            not Account.objects.filter(phone=phone).exists(),
            "Numéro indisponible.",
            409,
        )
        token = str(uuid.uuid4())
        old = sms.code_for(owner.phone, "Changement de numero, ancien contact", local)
        new = sms.code_for(phone, "Changement de numero, nouveau contact", local)
        expires = now() + mins(5)
        cache.set(
            key,
            seal(
                dict(
                    id=token,
                    source=digest(owner.phone),
                    target=phone,
                    proof=sms.proof(token, f"{old}:{new}", local),
                )
            ),
            300,
        )
        result = dict(id=token, expires=expires)
        if local:
            return dict(result, oldCode=old, newCode=new)
        return dict(result, delivery="sms")
    packed = cache.get(key)
    error = "Codes invalides ou expirés."
    require(packed, error)
    challenge = open_box(packed)
    limit("phone-check:" + challenge["id"], 5, 300)
    old, new = data["oldCode"], data["newCode"]
    require(
        all(isinstance(x, str) and re.fullmatch("[0-9]{6}", x) for x in (old, new)),
        error,
    )
    require(
        challenge["id"] == data["id"]
        and challenge["source"] == digest(owner.phone)
        and secrets.compare_digest(
            challenge["proof"], sms.proof(challenge["id"], f"{old}:{new}", local)
        )
        and cache.delete(key),
        error,
    )
    old_phone = owner.phone
    owner.phone = challenge["target"]
    owner.save(update_fields=["phone"])
    Session.objects.filter(pk=s.pk).update(sms_verified=False)
    _, counts = Session.objects.filter(owner=owner).exclude(pk=s.pk).delete()
    cache.delete_many(["otp" + digest(phone) for phone in (old_phone, owner.phone)])
    audit(
        owner,
        (
            "Numéro modifié · avis simulé à l’ancien contact"
            if local
            else "Numéro modifié"
        ),
        owner,
        owner,
    )
    transaction.on_commit(lambda: sms.notify_change(old_phone, local))
    return dict(
        changed=True, simulatedNotice=local, revoked=counts.get(Session._meta.label, 0)
    )
