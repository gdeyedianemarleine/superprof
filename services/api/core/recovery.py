"""Changement de numéro dans le pilote local, sans passerelle SMS."""

import re
import secrets
import uuid

from django.core.cache import cache
from django.db import transaction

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
        old, new = (f"{secrets.randbelow(1000000):06}" for _ in range(2))
        expires = now() + mins(5)
        cache.set(
            key,
            seal(
                dict(
                    id=token,
                    source=digest(owner.phone),
                    target=phone,
                    proof=digest(f"{token}:{old}:{new}"),
                )
            ),
            300,
        )
        return dict(id=token, oldCode=old, newCode=new, expires=expires)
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
            challenge["proof"], digest(f"{data['id']}:{old}:{new}")
        )
        and cache.delete(key),
        error,
    )
    old_phone = owner.phone
    owner.phone = challenge["target"]
    owner.save(update_fields=["phone"])
    _, counts = Session.objects.filter(owner=owner).exclude(pk=s.pk).delete()
    cache.delete_many(["otp" + digest(phone) for phone in (old_phone, owner.phone)])
    audit(owner, "Numéro modifié · avis simulé à l’ancien contact", owner, owner)
    # Boîte de simulation éphémère. Aucun numéro en clair ni dans le journal.
    transaction.on_commit(
        lambda: cache.set("notice:" + digest(old_phone), "Numéro MINPROF modifié.", 600)
    )
    return dict(
        changed=True, simulatedNotice=True, revoked=counts.get(Session._meta.label, 0)
    )
