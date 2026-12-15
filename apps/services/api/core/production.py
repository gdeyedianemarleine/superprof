"""Configuration de déploiement validée avant toute ouverture de connexion."""

import os
import re
from ipaddress import ip_address
from urllib.parse import parse_qsl, unquote, urlsplit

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


def neon_database(value):
    """N'accepter que les options Neon attendues, sans transmettre le DSN brut."""
    try:
        url = urlsplit(value)
        host = url.hostname or ""
        port = url.port
        query = parse_qsl(url.query, strict_parsing=True, keep_blank_values=True)
        user, password, name = (
            unquote(part, errors="strict")
            for part in (url.username or "", url.password or "", url.path[1:])
        )
    except ValueError:
        raise ImproperlyConfigured("DATABASE_URL incorrecte.") from None
    params = dict(query)
    ensure(
        url.scheme in {"postgres", "postgresql"}
        and public_dns(host)
        and host.endswith(".neon.tech")
        and port in {None, 5432}
        and not url.fragment
        and user
        and name
        and "/" not in name
        and len(password.strip()) >= 16
        and not any(ord(c) < 32 for c in user + password + name)
        and len(params) == len(query)
        and params.keys() <= {"sslmode", "channel_binding"}
        and params.get("sslmode", "verify-full") in {"require", "verify-full"}
        and params.get("channel_binding", "require") == "require",
        "DATABASE_URL",
    )
    return dict(
        HOST=host,
        PORT="5432",
        USER=user,
        PASSWORD=password,
        NAME=name,
        DISABLE_SERVER_SIDE_CURSORS=host.split(".")[0].endswith("-pooler"),
        OPTIONS=dict(
            sslmode="verify-full",
            sslrootcert=os.environ.get("SSL_CERT_FILE") or "system",
            channel_binding="require",
            connect_timeout=7,
        ),
    )


def direct_database(db):
    """Le pooler ne garantit pas les paramètres de session PostgreSQL."""
    if db["DISABLE_SERVER_SIDE_CURSORS"]:
        label, domain = db["HOST"].split(".", 1)
        ensure(re.fullmatch(r"ep-[a-z0-9-]+-pooler", label), "DATABASE_URL")
        db["HOST"] = label.removesuffix("-pooler") + "." + domain
        db["DISABLE_SERVER_SIDE_CURSORS"] = False
    return db


def isolated_database(db):
    direct_database(db)
    db["OPTIONS"]["options"] = "-c search_path=minprof,public"
    return db


def redis_url(env):
    ensure(
        env.get("MINPROF_REDIS_SINGLE_DB", "false") in {"true", "false"},
        "MINPROF_REDIS_SINGLE_DB",
    )
    # Upstash peut copier une ligne .env complète dans le champ Vercel.
    redis = env.get("REDIS_URL", "").strip().removeprefix("REDIS_URL=").strip()
    if len(redis) >= 2 and redis[0] in ("'", '"') and redis[-1] == redis[0]:
        redis = redis[1:-1]
    ensure(not any(c.isspace() for c in redis), "REDIS_URL")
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
    return redis


def cache_config(url, city, single):
    cache = {
        "BACKEND": "django.core.cache.backends.redis.RedisCache",
        "LOCATION": url + ("/0" if single else "/1"),
    }
    if single:
        cache["KEY_PREFIX"] = "minprof:" + city + ":cache"
    elif city != "abidjan":
        cache["KEY_PREFIX"] = "minprof:" + city
    return cache


def validate_sms(env):
    ensure(env.get("SMS_MODE") == "gateway", "SMS_MODE")
    sms = endpoint(env.get("SMS_GATEWAY_URL", ""), "SMS_GATEWAY_URL")
    ensure(
        sms.scheme == "https"
        and sms.username is None
        and sms.path.endswith("/messages")
        and public_dns(sms.hostname),
        "SMS_GATEWAY_URL",
    )
    user = env.get("SMS_GATEWAY_USER", "")
    ensure(user.strip() and ":" not in user, "SMS_GATEWAY_USER")
    ensure(env.get("SMS_GATEWAY_PASSWORD", "").strip(), "SMS_GATEWAY_PASSWORD")


def smtp_credentials(env):
    user = env.get("MINPROF_SMTP_USER", "")
    password = env.get("MINPROF_SMTP_PASSWORD", "")
    if env.get("MINPROF_SMTP_HOST", "").strip().lower() == "smtp-relay.brevo.com":
        return user.strip(), password.strip()
    return user, password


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
    if env.get("DATABASE_URL"):
        ensure(
            not any(
                env.get(k) for k in ("DB_HOST", "DB_NAME", "DB_USER", "DB_PASSWORD")
            ),
            "DATABASE_URL / DB_*",
        )
        db = neon_database(env["DATABASE_URL"])
    else:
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
    if env.get("MINPROF_DB_SCHEMA"):
        ensure(
            env["MINPROF_DB_SCHEMA"] == "minprof" and env.get("DATABASE_URL"),
            "MINPROF_DB_SCHEMA",
        )
        isolated_database(db)
    redis = redis_url(env)
    validate_sms(env)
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
        user, password = smtp_credentials(env)
        ensure(
            bool(user) == bool(password)
            and (
                bool(user) or env["MINPROF_SMTP_HOST"].lower() != "smtp-relay.brevo.com"
            ),
            "MINPROF_SMTP_USER / MINPROF_SMTP_PASSWORD",
        )
        sender = required("MINPROF_EMAIL_FROM").strip()
        try:
            validate_email(sender)
        except ValidationError:
            raise ImproperlyConfigured("Adresse d’envoi invalide.") from None
        ensure(public_dns(sender.rsplit("@", 1)[1]), "MINPROF_EMAIL_FROM")
    ensure(env.get("JEKO_ENABLED", "0") in ("0", "1"), "JEKO_ENABLED")
    if env.get("JEKO_ENABLED") == "1":
        ensure(jeko.configured(), "JEKO")
    return hosts, db, redis
