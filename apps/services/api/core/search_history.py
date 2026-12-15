"""Private, short-lived history of parent search criteria (P065)."""

from uuid import uuid4

from cryptography.fernet import InvalidToken
from django.core.cache import cache
from redis.exceptions import RedisError

from .common import Failure, digest, now, one, open_box, require, seal
from .models import Session
from .public_text import has_contact

ROUTES = {"me/search-history": "GET DELETE"}
PAGE = 5
MAX_ROWS = 20
CACHE_ERRORS = (OSError, RedisError, InvalidToken)
FIELDS = (
    "grade",
    "duration",
    "radius",
    "budget",
    "language",
    "minRating",
    "sort",
    "weights",
)


def _key(session):
    return "recent:" + digest(f"{session.owner_id}:{session.pk}")


def _rows(session):
    data = cache.get(_key(session))
    return open_box(data) if data else []


def _lock(session):
    # Serialize read/modify/write and deletion only for this authenticated session.
    return one(Session.objects.select_for_update(), pk=session.pk, expires__gt=now())


def remember(session, filters):
    if session.role != "parent":
        return
    # Never copy the query verbatim. No address, child, exact time, name or GPS.
    criteria = {k: filters[k] for k in FIELDS if k in filters}
    criteria["subjects"] = filters.get("subjects") or [filters["subject"]]
    criteria["planned"] = bool(filters.get("start"))
    language = criteria.get("language", "")
    if len(language) > 80 or has_contact(language) or has_contact(criteria["grade"]):
        return
    locked = _lock(session)
    try:
        rows = [r for r in _rows(session) if r["criteria"] != criteria]
        rows.insert(
            0, dict(id=str(uuid4()), created=now().isoformat(), criteria=criteria)
        )
        # Session expiry is fixed at login, even on repeated searches.
        ttl = min(8 * 3600, int((locked.expires - now()).total_seconds()))
        if ttl > 0:
            cache.set(_key(session), seal(rows[:MAX_ROWS]), timeout=ttl)
    except CACHE_ERRORS:
        # A failed history write must not discard live search results.
        return


def handle(r, p, id, s, d):
    require(s.role == "parent", "Accès réservé au parent.", 403)
    require(not d and set(r.query_params) <= {"before"})
    try:
        if r.method == "DELETE":
            require(not r.query_params)
            _lock(s)
            cache.delete(_key(s))
            return dict(cleared=True)
        rows = _rows(s)
        if "before" in r.query_params:
            require(len(r.query_params.getlist("before")) == 1)
            cursor = r.query_params["before"]
            start = next(
                (i + 1 for i, row in enumerate(rows) if row["id"] == cursor), None
            )
            require(start is not None, "Historique modifié. Rouvrez la liste.", 409)
            rows = rows[start:]
        return dict(
            items=rows[:PAGE], next=rows[PAGE - 1]["id"] if len(rows) > PAGE else None
        )
    except CACHE_ERRORS:
        raise Failure("Historique temporairement indisponible.", 503) from None
