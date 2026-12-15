"""Adresse de contact privée, sans changement du moyen d’authentification."""

import os
import re
import secrets
from uuid import uuid4

from django.conf import settings
from django.core.cache import cache
from django.core.exceptions import ValidationError
from django.core.mail import EmailMessage
from django.core.mail.backends.smtp import EmailBackend
from django.core.validators import validate_email

from . import sms
from .common import (
    Failure,
    audit,
    digest,
    limit,
    mins,
    now,
    one,
    open_box,
    require,
    seal,
)
from .models import Account, Session, VerifiedEmail

ROUTES = {
    "me/email": "GET DELETE",
    "me/email/challenge": "POST",
    "me/email/verify": "POST",
}
LOCAL = {"mailpit", "127.0.0.1", "::1", "localhost"}
INVALID = "Code invalide ou expiré."
UNAVAILABLE = "Envoi indisponible. Réessayez plus tard."


def configuration(session):
    host = os.getenv("MINPROF_SMTP_HOST", "").strip()
    security = os.getenv("MINPROF_SMTP_SECURITY", "starttls")
    sender = os.getenv("MINPROF_EMAIL_FROM", "noreply@minprof.test")
    user = os.getenv("MINPROF_SMTP_USER", "")
    password = os.getenv("MINPROF_SMTP_PASSWORD", "")
    if (
        not host
        or security not in ("local", "starttls", "tls")
        or bool(user) != bool(password)
    ):
        return None
    if security == "local":
        if host not in LOCAL or not settings.TESTING or user:
            return None
    elif host in LOCAL:
        if not settings.TESTING:
            return None
    else:
        if (
            os.getenv("MINPROF_SMTP_EXTERNAL") != "true"
            or not getattr(session, "sms_verified", False)
            or not sms.gateway_configured()
            or not os.getenv("MINPROF_EMAIL_FROM")
        ):
            return None
    default_port = {"local": "1025", "starttls": "587", "tls": "465"}[security]
    try:
        port = int(os.getenv("MINPROF_SMTP_PORT", default_port))
        validate_email(sender)
    except (ValueError, ValidationError):
        return None
    if not 1 <= port <= 65535:
        return None
    return sender, dict(
        host=host,
        port=port,
        username=user,
        password=password,
        use_tls=security == "starttls",
        use_ssl=security == "tls",
        timeout=6,
    )


def deliver(config, email, code):
    sender, params = config
    try:
        smtp = EmailBackend(**params)
        message = EmailMessage(
            "Confirmez votre adresse pour MINPROF",
            f"Votre code MINPROF est {code}. Il est valable 5 minutes. Ne le partagez pas. Si vous n’avez pas demandé cette vérification, ignorez ce message.",
            sender,
            [email],
            connection=smtp,
        )
        count = message.send(fail_silently=False)
    except (OSError, ValueError, UnicodeError):
        raise Failure(UNAVAILABLE, 503) from None
    require(count == 1, UNAVAILABLE, 503)


def normalize(value):
    require(
        isinstance(value, str) and not any(c in value for c in ("\n", "\r", "\x00")),
        "Adresse e-mail invalide.",
    )
    address = value.strip()
    require(len(address) <= 254, "Adresse e-mail invalide.")
    try:
        validate_email(address)
    except ValidationError:
        raise Failure("Adresse e-mail invalide.", 422) from None
    name, domain = address.rsplit("@", 1)
    require(name.isascii() and "." in domain, "Adresse e-mail invalide.")
    return name + "@" + domain.lower()


def handle(r, p, id, s, d):
    owner = one(Account.objects.select_for_update(), pk=s.owner_id, active=True)
    require(
        Session.objects.filter(
            pk=s.pk,
            owner=owner,
            expires__gt=now(),
            sms_verified=s.sms_verified,
            role=s.role,
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    eligible = (
        not owner.fixture and s.role in ("parent", "teacher") and s.role in owner.roles
    )
    config = configuration(s) if eligible else None
    key = f"email:active:{owner.pk}"

    def status():
        record = VerifiedEmail.objects.filter(owner=owner).first() if eligible else None
        return dict(
            email=open_box(record.address) if record else None,
            verified_at=record.verified_at.isoformat() if record else None,
            available=config is not None,
            local=config is not None and config[1]["host"] in LOCAL,
        )

    if r.method == "GET":
        return status()
    require(eligible, "Adresse privée indisponible pour ce compte.", 403)
    if r.method == "DELETE":
        cache.delete(key)
        if VerifiedEmail.objects.filter(owner=owner).delete()[0]:
            audit(owner, "Adresse e-mail retirée", owner)
        return status()
    require(config is not None, UNAVAILABLE, 503)
    if p.endswith("/challenge"):
        email = normalize(d.get("email"))
        limit(f"email:cooldown:{owner.pk}", 1, 60)
        limit(f"email:owner:{owner.pk}", 4, 3600)
        limit("email:recipient:" + digest(email.casefold()), 4, 3600)
        token = str(uuid4())
        code = f"{secrets.randbelow(1000000):06}"
        deliver(config, email, code)
        expires = now() + mins(5)
        cache.set(
            key,
            seal(
                dict(
                    id=token,
                    session=str(s.pk),
                    phone=digest(owner.phone),
                    target=email,
                    expires=expires.timestamp(),
                    proof=digest(token + ":" + code),
                )
            ),
            300,
        )
        audit(owner, "Code de vérification e-mail envoyé", owner)
        return dict(id=token, expires=expires.isoformat())
    packed = cache.get(key)
    require(packed, INVALID)
    challenge = open_box(packed)
    require(
        challenge["session"] == str(s.pk)
        and challenge["phone"] == digest(owner.phone)
        and challenge["id"] == d.get("id")
        and now().timestamp() < challenge["expires"],
        INVALID,
    )
    limit("email:attempts:" + challenge["id"], 5, 300)
    code = d.get("code")
    require(
        isinstance(code, str)
        and re.fullmatch("[0-9]{6}", code)
        and secrets.compare_digest(
            challenge["proof"], digest(challenge["id"] + ":" + code)
        )
        and cache.delete(key),
        INVALID,
    )
    VerifiedEmail.objects.update_or_create(
        owner=owner,
        defaults={"address": seal(challenge["target"]), "verified_at": now()},
    )
    audit(owner, "Adresse e-mail vérifiée", owner)
    return status()
