"""Vérification ponctuelle sans envoi ni affichage des appareils."""

import base64
import hashlib
import hmac
import json
import os
import time
from http.client import HTTPSConnection, HTTPException


def verify(request):
    digest = hashlib.sha256(
        request.headers.get("X-Minprof-Check", "").encode()
    ).hexdigest()
    if (
        not hmac.compare_digest(
            digest, "401f54175ae0a42d56cd80e3e9be4cf8ecdf301a70cddbb2ba048ee2c9dbfdc0"
        )
        or time.time() >= 1797344211
        or os.getenv("VERCEL_ENV") != "production"
        or request.method != "GET"
        or request.META.get("HTTP_HOST") != "superprof-apps.vercel.app"
    ):
        return {}
    if os.getenv("SMS_GATEWAY_URL") != "https://api.sms-gate.app/3rdparty/v1/messages":
        return {"check": "url"}
    user = os.getenv("SMS_GATEWAY_USER", "")
    password = os.getenv("SMS_GATEWAY_PASSWORD", "")
    if not user or not password or user != user.strip() or password != password.strip():
        return {"check": "format"}
    auth = base64.b64encode(f"{user}:{password}".encode()).decode()
    conn = HTTPSConnection("api.sms-gate.app", timeout=5)
    try:
        conn.request(
            "GET", "/3rdparty/v1/devices", headers={"Authorization": "Basic " + auth}
        )
        response = conn.getresponse()
        if response.status != 200:
            return {"check": response.status}
        devices = json.loads(response.read(65537))
        if not isinstance(devices, list):
            return {"check": "authenticated"}
        return {"check": "registered" if devices else "no_device"}
    except (OSError, HTTPException, ValueError):
        return {"check": "unavailable"}
    finally:
        conn.close()
