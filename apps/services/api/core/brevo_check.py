"""Contrôle temporaire du relais, sans destinataire ni message."""

import hashlib
import hmac
import os
import smtplib
import ssl
import time

from .production import smtp_credentials
from django.core.exceptions import ValidationError
from django.core.mail.backends.smtp import EmailBackend
from django.core.validators import validate_email


def verify(request):
    digest = hashlib.sha256(
        request.headers.get("X-Minprof-Check", "").encode()
    ).hexdigest()
    if (
        not hmac.compare_digest(
            digest, "9a32e5685dc56ec70db652d73ccee5e544961d93109c31115a07135c66b05f59"
        )
        or time.time() >= 1797347155
        or os.getenv("VERCEL_ENV") != "production"
        or request.method != "GET"
        or request.META.get("HTTP_HOST") != "superprof-apps.vercel.app"
    ):
        return {}
    host = os.getenv("MINPROF_SMTP_HOST", "")
    port = os.getenv("MINPROF_SMTP_PORT", "")
    security = os.getenv("MINPROF_SMTP_SECURITY", "")
    user, key = smtp_credentials(os.environ)
    if os.getenv("MINPROF_SMTP_EXTERNAL") != "true":
        return {"smtp": "external_disabled"}
    if host != "smtp-relay.brevo.com":
        return {"smtp": "host_invalid"}
    if (port, security) not in {("465", "tls"), ("587", "starttls")}:
        return {"smtp": "port_security_invalid"}
    if not user or not key:
        return {
            "smtp": (
                "missing_both"
                if not user and not key
                else "missing_user" if not user else "missing_key"
            )
        }
    if any(c.isspace() for c in user + key):
        return {"smtp": "internal_space"}
    try:
        validate_email(os.getenv("MINPROF_EMAIL_FROM", "").strip())
        sender="valid_format"
    except ValidationError:
        sender="invalid" if os.getenv("MINPROF_EMAIL_FROM", "").strip() else "missing"
    backend = EmailBackend(
        host=host,
        port=int(port),
        username=user,
        password=key,
        use_ssl=security == "tls",
        use_tls=security == "starttls",
        timeout=6,
    )
    try:
        backend.open()
        sock = backend.connection.sock
        if isinstance(sock, ssl.SSLSocket) and sock.version() in {"TLSv1.2", "TLSv1.3"}:
            return {"sender":sender,"smtp": "authenticated", "tls": sock.version()}
        return {"smtp": "tls_unconfirmed"}
    except smtplib.SMTPAuthenticationError:
        return {"sender":sender,"smtp": "auth_rejected"}
    except ssl.SSLError:
        return {"smtp": "tls_error"}
    except smtplib.SMTPException:
        return {"smtp": "smtp_error"}
    except TimeoutError:
        return {"smtp": "timeout"}
    except (OSError, ValueError):
        return {"smtp": "connection_error"}
    finally:
        if backend.connection:
            backend.connection.close()
