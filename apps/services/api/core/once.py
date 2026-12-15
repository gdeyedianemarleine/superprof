"""Contrôle éphémère limité au destinataire configuré côté serveur."""

import base64
import hashlib
import hmac
import json
import os
import re
import time
from http.client import HTTPSConnection

from django.http import Http404, JsonResponse
from redis import Redis
from .production import redis_url, validate_sms

DIGEST = "7edf1708628a4e22b61282f9b6a57892856b180f1ac9ebe15cb4c812f1ff3cb1"
EXPIRES = 1797344414
KEY = "minprof:sms:once:" + DIGEST
PATH = "/3rdparty/v1/messages"


def result(state):
    return JsonResponse({"state": state}, headers={"Cache-Control": "no-store"})


def once(request):
    token = request.headers.get("X-Minprof-Probe", "").encode()
    if (
        not hmac.compare_digest(hashlib.sha256(token).hexdigest(), DIGEST)
        or time.time() >= EXPIRES
        or request.method not in ("POST", "GET")
        or os.getenv("VERCEL_ENV") != "production"
        or request.META.get("HTTP_HOST") != "superprof-apps.vercel.app"
    ):
        raise Http404
    try:
        validate_sms(os.environ)
        if os.environ["SMS_GATEWAY_URL"] != "https://api.sms-gate.app" + PATH:
            return result("url_invalid")
        phone = re.sub(r"[ .-]", "", os.getenv("SMS_TEST_PHONE", "").strip())
        if not re.fullmatch(r"\+2250[157][0-9]{8}", phone):
            return result("invalid_number" if phone else "missing_number")
        user = os.environ["SMS_GATEWAY_USER"]
        password = os.environ["SMS_GATEWAY_PASSWORD"]
        auth = base64.b64encode(f"{user}:{password}".encode()).decode()
        headers = {"Authorization": "Basic " + auth, "Content-Type": "application/json"}
        conn = HTTPSConnection("api.sms-gate.app", timeout=7)
        with Redis.from_url(
            redis_url(os.environ), socket_timeout=3, socket_connect_timeout=3
        ) as cache:
            if request.method == "POST":
                if not cache.set(KEY, "locked", nx=True, ex=3600):
                    return result("locked")
                payload = json.dumps(
                    {
                        "textMessage": {
                            "text": "MINPROF - Test de la passerelle SMS. Aucune action requise."
                        },
                        "phoneNumbers": [phone],
                        "ttl": 300,
                    }
                )
                conn.request("POST", PATH, body=payload, headers=headers)
            else:
                receipt = cache.get(KEY + ":receipt")
                if not receipt:
                    return result("locked" if cache.exists(KEY) else "not_started")
                conn.request("GET", PATH + "/" + receipt.decode(), headers=headers)
            response = conn.getresponse()
            if response.status not in (200, 201, 202):
                return result("gateway_" + str(response.status))
            data = json.loads(response.read(32769))
            mid = data.get("id", "")
            if request.method == "POST" and re.fullmatch(r"[A-Za-z0-9_-]{1,128}", mid):
                cache.set(KEY + ":receipt", mid, ex=1800)
            state = data.get("state")
            return result(
                state
                if state
                in (
                    "Pending",
                    "Processed",
                    "Sent",
                    "Delivered",
                    "Failed",
                    "Cancelled",
                    "Sending",
                    "Enqueued",
                )
                else "accepted"
            )
    except Exception:
        return result("unknown")
    finally:
        if "conn" in locals():
            conn.close()
