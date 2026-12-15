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
            or time.time() >= 1797359010
            or not secrets.compare_digest(hashlib.sha256(
                request.headers.get("X-Minprof-Probe", "").encode()).hexdigest(), "d970d1cfb96fc903c7ee72f8c695856f022afaa455e41ecaded126466c7e0a4a")):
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
                return result("missing_account")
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
