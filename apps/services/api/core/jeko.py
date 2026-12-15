"""Jèko Partner API. Aucun environnement de test chez le prestataire."""

import json
import os
import re
from http.client import HTTPSConnection, HTTPException
from urllib.parse import urlsplit
from uuid import UUID

METHODS = ("wave", "orange", "mtn", "moov", "djamo", "jeko")
_PATH = "/partner_api/payment_requests"
_LIMIT = 65536


class JekoError(Exception):
    def __init__(self):
        super().__init__("Vérification Jèko indisponible.")


def _require(condition):
    if not condition:
        raise JekoError()


def _uuid(value):
    _require(isinstance(value, (UUID, str)))
    value = str(value)
    _require(re.fullmatch(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", value))
    return value


def _return_url(value):
    _require(re.fullmatch(r"https://[!-~]{1,2048}", value) and "\\" not in value)
    try:
        parts = urlsplit(value)
    except ValueError:
        raise JekoError() from None
    _require(
        re.fullmatch(r"(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}", parts.netloc)
        and not parts.fragment
    )
    return value


def _config():
    _require(os.getenv("JEKO_ENABLED") == "1")
    config = {}
    for key in ("API_KEY", "API_KEY_ID"):
        value = os.getenv("JEKO_" + key, "")
        _require(re.fullmatch(r"[!-~]{1,2048}", value))
        config[key] = value
    config["storeId"] = _uuid(os.getenv("JEKO_STORE_ID"))
    for field, key in (("successUrl", "SUCCESS"), ("errorUrl", "ERROR")):
        config[field] = _return_url(os.getenv("JEKO_" + key + "_URL", ""))
    return config


def configured():
    try:
        _config()
    except JekoError:
        return False
    return True


def payment_methods():
    """Moyens autorisés pour les nouvelles demandes, dans l'ordre du magasin."""
    value = os.getenv("JEKO_PAYMENT_METHODS")
    if value is None:
        return METHODS
    methods = tuple(token.strip() for token in value.split(","))
    if len(set(methods)) != len(methods) or any(m not in METHODS for m in methods):
        return ()
    return methods


def _request(cfg, path, body):
    headers = {
        "X-API-KEY": cfg["API_KEY"],
        "X-API-KEY-ID": cfg["API_KEY_ID"],
        "Accept": "application/json",
        "Content-Type": "application/json",
    }
    # Hôte fixe, vérification TLS native et aucune redirection HTTP.
    conn = HTTPSConnection("api.jeko.africa", timeout=8)
    try:
        if body is None:
            conn.request("GET", path, headers=headers)
        else:
            conn.request("POST", path, json.dumps(body).encode(), headers)
        response = conn.getresponse()
        _require(response.status == 200)
        raw = response.read(_LIMIT + 1)
        _require(len(raw) <= _LIMIT)
        data = json.loads(raw.decode("utf8"))
        _require(isinstance(data, dict))
        delay = response.getheader("Retry-After") or ""
        return data, (
            min(3600, max(1, int(delay))) if re.fullmatch(r"[0-9]{1,9}", delay) else 60
        )
    except (OSError, HTTPException, ValueError, RecursionError):
        raise JekoError() from None
    finally:
        conn.close()


def _payment(reference, amount_xof, method, request_id=None):
    _require(type(amount_xof) is int and 1 <= amount_xof <= (2**53 - 1) // 100)
    _require(
        isinstance(reference, str) and re.fullmatch(r"[A-Za-z0-9_-]{5,100}", reference)
    )
    _require(method in METHODS)
    cfg = _config()
    identity = dict(storeId=cfg["storeId"], reference=reference)
    if request_id is None:
        details = dict(
            paymentMethod=method, successUrl=cfg["successUrl"], errorUrl=cfg["errorUrl"]
        )
        payload = dict(
            **identity,
            amountCents=amount_xof * 100,
            currency="XOF",
            paymentDetails=dict(type="redirect", data=details)
        )
        data, delay = _request(cfg, _PATH, payload)
    else:
        data, delay = _request(cfg, _PATH + "/" + request_id, None)
    identifier = _uuid(data.get("id"))
    expected = dict(**identity, type="redirect", paymentMethod=method)
    _require(all(data.get(k) == v for k, v in expected.items()))
    status = data.get("status")
    _require(status in ("pending", "error", "success"))
    link = data.get("redirectUrl") or ""
    if link or request_id is None:
        _require(link == "https://pay.jeko.africa/pay_request/pr/" + identifier)
    if request_id is None:
        _require(status == "pending")
    else:
        _require(identifier == request_id)
    if status == "success":
        transaction = data.get("transaction")
        _require(
            isinstance(transaction, dict) and transaction.get("status") == "success"
        )
        amount = transaction.get("amount")
        _require(
            isinstance(amount, dict)
            and type(amount.get("amount")) is int
            and amount["amount"] == amount_xof * 100
            and amount.get("currency") == "XOF"
        )
    return dict(id=identifier, status=status, redirectUrl=link, retry_after=delay)


def create(reference, amount_xof, method):
    # Une restriction de collecte ne doit jamais bloquer un rapprochement.
    _require(method in payment_methods())
    return _payment(reference, amount_xof, method)


def retrieve(request_id, reference, amount_xof, method):
    return _payment(reference, amount_xof, method, _uuid(request_id))
