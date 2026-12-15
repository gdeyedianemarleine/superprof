"""Codes à usage unique et adaptateur SMS Gateway for Android auto-hébergé."""

import base64
import json
import os
import re
import secrets
from http.client import HTTPSConnection, HTTPException
from urllib.parse import urlsplit

from django.conf import settings
from django.core.cache import cache

from .common import Failure, digest, require
from .models import Account

UNAVAILABLE = "Service SMS indisponible. Réessayez plus tard."
INVALID = "Code invalide ou expiré."


def simulated():
    mode = os.getenv("SMS_MODE", "simulation" if settings.TESTING else "disabled")
    require(
        mode == "gateway" or (mode == "simulation" and settings.TESTING),
        UNAVAILABLE,
        503,
    )
    return mode == "simulation"


def _config():
    url = urlsplit(os.environ["SMS_GATEWAY_URL"])
    username = os.environ["SMS_GATEWAY_USER"]
    password = os.environ["SMS_GATEWAY_PASSWORD"]
    require(
        url.scheme == "https"
        and url.hostname
        and url.port != 0
        and url.path.endswith("/messages")
        and url.username is None
        and not url.query
        and not url.fragment
        and username.strip()
        and ":" not in username
        and password.strip(),
        UNAVAILABLE,
        503,
    )
    return url, username, password


def gateway_configured():
    try:
        if simulated():
            return False
        _config()
        return True
    except (Failure, KeyError, ValueError):
        return False


def _post(phone, text):
    url, username, password = _config()
    auth = base64.b64encode(f"{username}:{password}".encode()).decode()
    payload = json.dumps(
        dict(textMessage=dict(text=text), phoneNumbers=[phone], ttl=300)
    )
    # Connexion directe, certificat validé et aucune redirection des identifiants.
    connection = HTTPSConnection(url.hostname, url.port, timeout=4)
    try:
        connection.request(
            "POST",
            url.path,
            body=payload,
            headers={
                "Authorization": f"Basic {auth}",
                "Content-Type": "application/json",
            },
        )
        response = connection.getresponse()
        require(response.status in (200, 201, 202), UNAVAILABLE, 503)
        receipt = json.loads(response.read(8193))
        require(
            isinstance(receipt, dict)
            and isinstance(receipt.get("id"), str)
            and receipt["id"].strip()
            and receipt.get("state") not in ("Failed", "Cancelled", "Cancelling"),
            UNAVAILABLE,
            503,
        )
    finally:
        connection.close()


def send(phone, text):
    require(
        re.fullmatch(r"\+2250[157][0-9]{8}", phone)
        and not Account.objects.filter(phone=phone, fixture=True).exists(),
        UNAVAILABLE,
        503,
    )
    try:
        _post(phone, text)
    except (
        KeyError,
        ValueError,
        OSError,
        HTTPException,
        OverflowError,
        RecursionError,
    ):
        raise Failure(UNAVAILABLE, 503) from None


def code_for(phone, purpose, local):
    code = f"{secrets.randbelow(1000000):06}"
    if not local:
        send(
            phone,
            f"MINPROF - {purpose}. Code {code} valable 5 min. Ne le partagez jamais.",
        )
    return code


def proof(key, code, local):
    return digest(f"otp:{local}:{key}:{code}")


def challenge(key, phone, purpose):
    local = simulated()
    code = code_for(phone, purpose, local)
    cache.set(key, proof(key, code, local), 300)
    return {"localCode": code} if local else {"delivery": "sms"}


def verify(key, code):
    local = simulated()
    expected = cache.get(key)
    require(
        isinstance(code, str)
        and re.fullmatch("[0-9]{6}", code)
        and isinstance(expected, str)
        and secrets.compare_digest(expected, proof(key, code, local))
        and cache.delete(key),
        INVALID,
    )
    return not local


def notify_change(phone, local):
    if local:
        cache.set("notice:" + digest(phone), "Numéro MINPROF modifié.", 600)
        return
    try:
        send(
            phone,
            "MINPROF - Votre numero a change. Si vous n'etes pas a l'origine de ce changement, contactez l'assistance.",
        )
    except Failure:
        # La modification est déjà validée. Ne pas inciter à la soumettre à nouveau.
        import logging

        logging.getLogger(__name__).warning(
            "Avis de changement de numéro non transmis."
        )
