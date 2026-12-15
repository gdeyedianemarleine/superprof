"""Configuration de déploiement validée avant toute ouverture de connexion."""

import re
from ipaddress import ip_address
from urllib.parse import unquote, urlsplit

from django.core.exceptions import ImproperlyConfigured, ValidationError
from django.core.validators import validate_email

from . import jeko


def ensure(valid, field):
    if not valid:
        raise ImproperlyConfigured(f"Configuration de production invalide ({field}).")


def internal(host):
    if host in {"localhost", "db", "redis"}:
        return True
    try:
        return ip_address(host).is_private
    except ValueError:
        return False


def public_dns(host):
    return (
        len(host) <= 253
        and re.fullmatch(
            r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}", host
        )
        and host.split(".")[-1]
        not in {"localhost", "local", "invalid", "test", "example"}
    )


def endpoint(value, field):
    try:
        url = urlsplit(value)
        ensure(
            url.hostname and not url.query and not url.fragment and url.port != 0, field
        )
        return url
    except ValueError:
        raise ImproperlyConfigured(f"URL incorrecte ({field}).") from None


def configure(env):
    """Retourne les paramètres vérifiés sans jamais journaliser les valeurs."""

    def required(name, minimum=1):
        value = env.get(name, "")
        ensure(len(value.strip()) >= minimum, name)
        return value

    secret = required("DJANGO_SECRET", 50)
    ensure(
        len(set(secret)) >= 15 and not secret.startswith("django-insecure-"),
        "DJANGO_SECRET",
    )
    hosts = [h.strip().lower() for h in required("MINPROF_ALLOWED_HOSTS").split(",")]
    ensure(all(public_dns(h) for h in hosts), "MINPROF_ALLOWED_HOSTS")
    ensure(
        env.get("MINPROF_TRUST_PROXY", "false") in {"true", "false"},
        "MINPROF_TRUST_PROXY",
    )
    dbhost = required("DB_HOST")
    sslmode = env.get("DB_SSLMODE", "verify-full")
    ensure(
        sslmode == "verify-full" or (sslmode == "disable" and internal(dbhost)),
        "DB_SSLMODE",
    )
    port = env.get("DB_PORT", "5432")
    ensure(port.isdigit() and len(port) <= 5 and 0 < int(port) <= 65535, "DB_PORT")
    options = {"sslmode": sslmode, "connect_timeout": 7}
    if env.get("DB_SSLROOTCERT"):
        options["sslrootcert"] = env["DB_SSLROOTCERT"]
    db = dict(
        HOST=dbhost,
        NAME=required("DB_NAME"),
        USER=required("DB_USER"),
        PASSWORD=required("DB_PASSWORD", 16),
        PORT=port,
        OPTIONS=options,
    )
    redis = required("REDIS_URL")
    url = endpoint(redis, "REDIS_URL")
    ensure(
        url.scheme == "rediss" or (url.scheme == "redis" and internal(url.hostname)),
        "REDIS_URL",
    )
    ensure(
        len(unquote(url.password or "")) >= 16 and url.path in {"", "/", "/0"},
        "REDIS_URL",
    )
    redis = redis.removesuffix("/0").rstrip("/")
    ensure(env.get("SMS_MODE") == "gateway", "SMS_MODE")
    sms = endpoint(required("SMS_GATEWAY_URL"), "SMS_GATEWAY_URL")
    ensure(
        sms.scheme == "https"
        and sms.username is None
        and sms.path.endswith("/messages")
        and public_dns(sms.hostname),
        "SMS_GATEWAY_URL",
    )
    ensure(":" not in required("SMS_GATEWAY_USER"), "SMS_GATEWAY_USER")
    required("SMS_GATEWAY_PASSWORD")
    if env.get("MINPROF_SMTP_HOST") or env.get("MINPROF_SMTP_EXTERNAL") == "true":
        ensure(
            env.get("MINPROF_SMTP_EXTERNAL") == "true"
            and public_dns(required("MINPROF_SMTP_HOST")),
            "MINPROF_SMTP_EXTERNAL / MINPROF_SMTP_HOST",
        )
        ensure(
            env.get("MINPROF_SMTP_SECURITY", "starttls") in {"starttls", "tls"},
            "MINPROF_SMTP_SECURITY",
        )
        smtp_port = env.get("MINPROF_SMTP_PORT", "587")
        ensure(
            smtp_port.isdigit() and len(smtp_port) <= 5 and 0 < int(smtp_port) <= 65535,
            "MINPROF_SMTP_PORT",
        )
        ensure(
            bool(env.get("MINPROF_SMTP_USER"))
            == bool(env.get("MINPROF_SMTP_PASSWORD")),
            "MINPROF_SMTP_USER / MINPROF_SMTP_PASSWORD",
        )
        sender = required("MINPROF_EMAIL_FROM")
        try:
            validate_email(sender)
        except ValidationError:
            raise ImproperlyConfigured("Adresse d’envoi invalide.") from None
        ensure(public_dns(sender.rsplit("@", 1)[1]), "MINPROF_EMAIL_FROM")
    ensure(env.get("JEKO_ENABLED", "0") in ("0", "1"), "JEKO_ENABLED")
    if env.get("JEKO_ENABLED") == "1":
        ensure(jeko.configured(), "JEKO")
    return hosts, db, redis
