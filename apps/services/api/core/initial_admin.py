import os, secrets, hashlib, time
from django.db import transaction, connection
from django.http import Http404, JsonResponse
from django.middleware.csrf import get_token
from django.core.cache import cache
from django.db.models import Q
from .common import audit, Failure, digest
from .models import Account, Event, Session, Booking
from .recovery import normalize
from .sms import gateway_configured

HOST = "superprof-apps.vercel.app"
ACTION = "Conversion initiale admin"


def state(request):
    if (request.method not in ("GET", "POST") or request.body
            or request.get_host() != HOST or not request.is_secure()
            or os.getenv("VERCEL_ENV") != "production"
            or os.getenv("VERCEL_PROJECT_PRODUCTION_URL") != HOST
            or os.getenv("MINPROF_DB_SCHEMA") != "minprof"
            or time.time() >= 1797360218
            or not secrets.compare_digest(hashlib.sha256(
                request.headers.get("X-Minprof-Probe", "").encode()).hexdigest(), "07858f1adec2cb0306b1ee5437e032e50d6fbbb933c2cafb5a58c10c52667b5e")):
        raise Http404
    def result(value):
        return JsonResponse({"state": value, "csrf": get_token(request)},
                            headers={"Cache-Control": "private, no-store"})
    if not gateway_configured():
        return result("sms_unavailable")
    raw = os.getenv("MINPROF_ADMIN_PHONE", "").strip()
    if not raw:
        return result("missing")
    try:
        number = normalize(raw)
    except Failure:
        return result("invalid")
    try:
        with transaction.atomic():
            with connection.cursor() as cur:
                cur.execute("SELECT current_schema()")
                if cur.fetchone()[0] != "minprof":
                    return result("schema")
                if request.method == "POST":
                    cur.execute("SELECT pg_advisory_xact_lock(7184099281)")
            owner = Account.objects.select_for_update().filter(phone=number).first()
            if not owner:
                clients = Account.objects.filter(active=True, fixture=False).filter(
                    Q(roles=["parent"]) | Q(roles=["teacher"])
                )
                if not clients.exists():
                    return result("no_active_clients")
                if clients.filter(phone__in=[number[4:], number[1:]]).exists():
                    return result("stored_format")
                return result("different_number")
            if owner.fixture:
                return result("fixture")
            if not owner.active:
                return result("inactive")
            sessions = Session.objects.filter(owner=owner)
            if owner.roles == ["admin"]:
                if Event.objects.filter(resource=owner.pk, action=ACTION).exists():
                    if sessions.exclude(role="admin", sms_verified=True).exists():
                        return result("check_sessions")
                    return result("verified")
                return result("already_admin")
            if owner.roles not in (["parent"], ["teacher"]):
                return result("role_conflict")
            if Account.objects.filter(roles__contains=["admin"]).exists():
                return result("other_admin")
            if Booking.objects.filter(Q(tutor=owner) | Q(quote__parent=owner)).exists():
                return result("booking_review")
            if request.method != "POST":
                return result("ready")
            cache.delete("otp" + digest(number))
            sessions.delete()
            owner.roles = ["admin"]
            owner.version += 1
            owner.save(update_fields=["roles", "version"])
            audit(None, ACTION, owner)
        return result("converted")
    except Exception:
        return result("unconfirmed")
