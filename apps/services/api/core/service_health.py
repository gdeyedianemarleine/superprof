"""Diagnostic de préouverture, sans envoi de SMS ni écriture Redis."""

import os
from threading import Lock
from time import monotonic

from django.core.exceptions import ImproperlyConfigured
from redis import Redis
from redis.exceptions import RedisError
from redis.retry import Retry
from redis.backoff import NoBackoff

from .production import redis_url, validate_sms

_lock = Lock()
_until = 0
_result = {}


def check(env):
    result = {"sms": "configuration_required", "redis": "configuration_required"}
    try:
        validate_sms(env)
        result["sms"] = "configured"
    except ImproperlyConfigured:
        pass
    try:
        url = redis_url(env)
    except ImproperlyConfigured:
        if env.get("REDIS_URL", "").strip():
            result["redis"] = (
                "invalid_mode"
                if env.get("MINPROF_REDIS_SINGLE_DB", "false") not in {"true", "false"}
                else "invalid_url"
            )
        return result
    result["redis"] = "unavailable"
    try:
        for db in (0,) if env.get("MINPROF_REDIS_SINGLE_DB") == "true" else (0, 1):
            with Redis.from_url(
                f"{url}/{db}",
                socket_connect_timeout=2,
                socket_timeout=2,
                retry=Retry(NoBackoff(), 0),
            ) as client:
                if not client.ping():
                    return result
        result["redis"] = "reachable"
    except (RedisError, OSError, ValueError):
        pass
    return result


def services():
    global _until, _result
    with _lock:
        if monotonic() >= _until:
            _result = check(os.environ)
            _until = monotonic() + 300
        return _result
