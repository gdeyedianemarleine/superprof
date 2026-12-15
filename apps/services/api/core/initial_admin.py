import os, secrets, hashlib, time
from django.db import transaction, connection
from django.http import Http404, JsonResponse
from django.middleware.csrf import get_token
from .common import audit, Failure
from .models import Account, Event
from .recovery import normalize
from .sms import gateway_configured

HOST = "superprof-apps.vercel.app"
ACTION = "Création interne admin"


def state(request):
    if (request.method not in ("GET", "POST") or request.body
            or request.get_host() != HOST or not request.is_secure()
            or os.getenv("VERCEL_ENV") != "production"
            or os.getenv("VERCEL_PROJECT_PRODUCTION_URL") != HOST
            or os.getenv("MINPROF_DB_SCHEMA") != "minprof"
            or time.time() >= 1797355476
            or not secrets.compare_digest(hashlib.sha256(
                request.headers.get("X-Minprof-Probe", "").encode()).hexdigest(), "68077f8e92f91b85551817f4be96d93c55b263ab27f746a1010bd2e6adb47766")):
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
            existing = Account.objects.filter(phone=number).first()
            if existing:
                if existing.roles != ["admin"] or not existing.active or existing.fixture:
                    return result("occupied")
                if Event.objects.filter(resource=existing.pk, action=ACTION).exists():
                    return result("verified")
                return result("already_admin")
            if Account.objects.filter(roles__contains=["admin"]).exists():
                return result("other_admin")
            if request.method != "POST":
                return result("ready")
            owner = Account.objects.create(phone=number, roles=["admin"], name="Équipe MINPROF")
            audit(None, ACTION, owner)
        return result("created")
    except Exception:
        return result("unconfirmed")
