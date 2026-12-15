import os, hashlib, hmac, time, smtplib
from django.http import Http404, JsonResponse
from django.core.validators import validate_email
from django.core.exceptions import ValidationError
from django.core.mail import EmailMultiAlternatives
from django.core.mail.backends.smtp import EmailBackend
from redis import Redis
from .production import redis_url, smtp_credentials

DIGEST = "be705022f437dcb006db2bc96da454e92c6b6b85ccc87b0d18df67618c774db1"
EXPIRY = 1797347949
SUBJECT = "MINPROF — Test de réception des e-mails"
TEXT = """Bonjour,

Ce message vous permet de vérifier que les e-mails de MINPROF arrivent bien dans votre boîte de réception.

Aucune action n’est nécessaire. Ce test ne crée pas de compte et ne modifie aucune réservation.

L’équipe MINPROF
Cours à domicile en Côte d’Ivoire"""
HTML = """<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"></head>
<body style="margin:0;background:#f3f7f5;font-family:Arial,sans-serif;color:#142d43">
<table role="presentation" width="100%" cellspacing="0" cellpadding="0"><tr><td align="center" style="padding:24px 12px">
<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:560px;background:#ffffff;border-radius:16px;border:1px solid #d9e4e0">
<tr><td style="background:#006758;color:white;padding:24px;border-radius:16px 16px 0 0;font-size:22px;font-weight:bold;letter-spacing:2px">MINPROF</td></tr>
<tr><td style="padding:28px 24px;font-size:16px;line-height:1.55">
<h1 style="margin:0 0 20px;font-size:24px;line-height:1.25">Test de réception des e-mails</h1>
<p>Bonjour,</p>
<p>Ce message vous permet de vérifier que les e-mails de MINPROF arrivent bien dans votre boîte de réception.</p>
<p style="background:#d8f3e8;color:#006758;padding:16px;border-radius:10px"><strong>Aucune action n’est nécessaire.</strong><br>Ce test ne crée pas de compte et ne modifie aucune réservation.</p>
<p style="margin:24px 0 0"><strong>L’équipe MINPROF</strong><br><span style="font-size:14px;color:#496174">Cours à domicile en Côte d’Ivoire</span></p>
</td></tr></table></td></tr></table></body></html>"""


def result(state):
    return JsonResponse({"state": state}, headers={"Cache-Control": "no-store"})


def once(request):
    if (
        time.time() >= EXPIRY
        or os.getenv("VERCEL_ENV") != "production"
        or request.method not in ("GET", "POST")
        or request.META.get("HTTP_HOST") != "superprof-apps.vercel.app"
        or not hmac.compare_digest(
            hashlib.sha256(
                request.headers.get("X-Minprof-Probe", "").encode()
            ).hexdigest(),
            DIGEST,
        )
    ):
        raise Http404
    env = os.environ
    user, password = smtp_credentials(env)
    if (
        env.get("MINPROF_SMTP_HOST") != "smtp-relay.brevo.com"
        or env.get("MINPROF_SMTP_PORT") != "465"
        or env.get("MINPROF_SMTP_SECURITY") != "tls"
        or env.get("MINPROF_SMTP_EXTERNAL") != "true"
        or not user
        or not password
    ):
        return result("configuration")
    sender = env.get("MINPROF_EMAIL_FROM", "").strip()
    recipient = env.get("EMAIL_TEST_RECIPIENT", "").strip()
    try:
        for addr in (sender, recipient):
            if any(c in addr for c in "\r\n,;<>"):
                return result("invalid_address")
            validate_email(addr)
    except ValidationError:
        return result("invalid_address")
    key = "minprof:email:once:" + DIGEST
    try:
        with Redis.from_url(
            redis_url(env), socket_timeout=3, socket_connect_timeout=3
        ) as cache:
            if request.method == "GET":
                return result("locked" if cache.exists(key) else "not_started")
            mail = EmailMultiAlternatives(
                SUBJECT, TEXT, f"MINPROF <{sender}>", [recipient]
            )
            mail.attach_alternative(HTML, "text/html")
            backend = EmailBackend(
                host="smtp-relay.brevo.com",
                port=465,
                use_ssl=True,
                use_tls=False,
                username=user,
                password=password,
                timeout=8,
            )
            if not cache.set(key, "locked", nx=True, ex=3600):
                return result("locked")
            try:
                return result(
                    "accepted" if backend.send_messages([mail]) == 1 else "not_accepted"
                )
            finally:
                if backend.connection:
                    backend.connection.close()
    except smtplib.SMTPAuthenticationError:
        return result("auth_error")
    except smtplib.SMTPResponseException as e:
        return result("smtp_" + str(e.smtp_code))
    except Exception:
        return result("uncertain")
