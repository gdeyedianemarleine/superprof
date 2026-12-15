"""A267–269, A272, A275. Mesures locales pour l'administration Web."""

from time import perf_counter

from django.conf import settings
from django.db import connection
from django.db.migrations.loader import MigrationLoader
from django.db.models import Count, Q

from . import email_verification, jeko, sms
from .common import audit, limit, now, require
from .models import Checkout, InboxDelivery, Ticket

RETRY = "admin/platform-status/retry-inbox"
ROUTES = {"admin/platform-status": "GET", RETRY: "POST"}


def failed_signals():
    return InboxDelivery.objects.filter(
        due=None,
        event__delivered=None,
        event__recipient__fixture=False,
        event__recipient__active=True,
    )


def database_status():
    start = perf_counter()
    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT extname FROM pg_extension WHERE extname IN ('postgis', 'btree_gist')"
        )
        extensions = {row[0] for row in cursor.fetchall()}
    elapsed = round((perf_counter() - start) * 1000)
    loader = MigrationLoader(connection)
    expected = {node for node in loader.disk_migrations if node[0] == "core"}
    pending = expected.difference(loader.applied_migrations)
    return dict(
        latencyMs=elapsed,
        postgis="postgis" in extensions,
        btreeGist="btree_gist" in extensions,
        applied=len(expected) - len(pending),
        pending=len(pending),
    )


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and s.sms_verified
        and not s.owner.fixture
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    require(not r.query_params)
    if p == RETRY:
        require(set(d) == {"confirm"} and d["confirm"] is True)
        limit(f"retry-inbox:{s.owner_id}", 3, 60)
        # L'API exécute le traitement sous transaction. Les notifications ne
        # sont pas recréées. Le worker ne reçoit que leurs identifiants.
        keys = list(
            failed_signals()
            .select_for_update(of=("self",), skip_locked=True)
            .order_by("event__created", "event_id")
            .values_list("event_id", flat=True)[:100]
        )
        count = failed_signals().filter(event_id__in=keys).update(
            attempts=0, due=now()
        )
        audit(s.owner, f"Reprise des alertes internes · {count}", s.owner)
        return dict(queued=count)
    require(not d)
    cache = settings.CACHES["default"]
    # Les validateurs lisent la configuration locale sans solliciter les services.
    configured = dict(
        redis=cache.get("BACKEND") == "django.core.cache.backends.redis.RedisCache"
        and bool(cache.get("LOCATION")),
        sms=sms.gateway_configured(),
        email=bool(email_verification.configuration(s)),
        jeko=jeko.configured(),
    )
    real = dict(booking__tutor__fixture=False, booking__quote__parent__fixture=False)
    attention = (
        Ticket.objects.filter(**real)
        .exclude(state="Clôturé")
        .aggregate(tickets=Count("pk"), unassigned=Count("pk", filter=Q(agent=None)))
    )
    attention["inboxFailed"] = failed_signals().count()
    attention["payments"] = Checkout.objects.filter(
        **real, state__in=["review", "uncertain"]
    ).count()
    return dict(
        database=database_status(),
        configured=configured,
        attention=attention,
        updated=now(),
        environment=settings.ENV,
    )
