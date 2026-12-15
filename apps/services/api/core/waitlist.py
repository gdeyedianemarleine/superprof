"""F57. Une seule notification interne explicite, sans mise en option."""

from django.conf import settings
from django.db import transaction

from .common import audit, date, limit, mins, now, one, require, sec
from .geo import candidates
from .models import Account, Home, Search
from .public_text import has_contact
from .waitlist_models import WaitEntry

ROUTES = {"me/waitlist": "GET POST", "me/waitlist/<uuid:id>": "DELETE"}
LIMIT = 5
NOTICE = (
    "Une offre compatible a été repérée. Relancez la recherche. Aucune séance réservée."
)


def view(row):
    f = row.filters
    return dict(
        id=str(row.pk),
        subject=f["subject"],
        grade=f["grade"],
        language=f.get("language", ""),
        area=row.home.area,
        duration=f["duration"],
        budget=f["budget"],
        radius=f["radius"],
        start=f.get("start"),
        expires=row.expires.isoformat(),
        **{k: f[k] for k in ("subjects", "minRating", "publicName") if k in f},
    )


def matches(home, filters, instant):
    start = date(filters["start"]) if filters.get("start") else instant + mins(45)
    return bool(candidates(home.owner, home, filters, start, instant, page_size=1))


@transaction.atomic
def handle(r, p, id, s, d):
    require(s.role == "parent", "Accès réservé au parent.", 403)
    require(not r.query_params)
    own = WaitEntry.objects.filter(home__owner_id=s.owner_id)
    if r.method == "GET":
        require(not d)
        rows = (
            own.select_related("home")
            .filter(home__archived=False, expires__gt=now())
            .order_by("expires", "pk")
        )
        return dict(items=[view(item) for item in rows], limit=LIMIT)
    limit(f"wait:{s.owner_id}", 30, 600)
    if r.method == "DELETE":
        require(not d)
        one(own.select_for_update(of=("self",)), pk=id).delete()
        return dict(removed=True)
    require(set(d) == {"search"} and isinstance(d["search"], str))
    # Sérialiser quota et créations pour le compte, y compris entre deux sessions.
    owner = one(
        Account.objects.select_for_update(),
        pk=s.owner_id,
        active=True,
        roles__contains=["parent"],
    )
    search = one(Search.objects, pk=d["search"], session=s, home__owner=owner)
    home = one(
        Home.objects.select_for_update(), pk=search.home_id, owner=owner, archived=False
    )
    instant = now()
    require(search.expires > instant, "Recherche expirée. Relancez-la.", 410)
    filters = {
        k: search.filters[k]
        for k in ("subject", "grade", "duration", "budget", "radius")
    }
    for key in ("subjects", "minRating", "publicName"):
        if key in search.filters:
            filters[key] = search.filters[key]
    if search.filters.get("language"):
        language = search.filters["language"]
        require(len(language) <= 100 and not has_contact(language), "Langue invalide.")
        filters["language"] = language
    expires = instant + mins(60)
    if search.filters.get("start"):
        filters["start"] = search.filters["start"]
        expires = min(date(filters["start"]), instant + mins(7 * 1440))
    require(expires > instant, "Horaire dépassé. Relancez la recherche.", 410)
    active = own.filter(home__archived=False, expires__gt=instant)
    existing = active.filter(home=home, filters=filters).first()
    if existing:
        return view(existing)
    require(
        active.count() < LIMIT,
        "Supprimez une alerte avant d’en ajouter une autre.",
        409,
    )
    require(
        not matches(home, filters, instant),
        "Une offre est déjà disponible. Actualisez la recherche.",
        409,
    )
    own.filter(home=home, filters=filters, expires__lte=instant).delete()
    return view(
        WaitEntry.objects.create(
            home=home, filters=filters, expires=expires, next_check=instant
        )
    )


@transaction.atomic
def check(pk):
    # Les verrous incluent le compte et le domicile pour respecter retrait et suspension.
    entry = (
        WaitEntry.objects.select_related("home__owner")
        .select_for_update(skip_locked=True)
        .filter(pk=pk, next_check__lte=now())
        .first()
    )
    if not entry:
        return
    owner = entry.home.owner
    instant = now()
    if (
        entry.expires <= instant
        or entry.home.archived
        or not owner.active
        or "parent" not in owner.roles
        or (settings.EXTERNAL and owner.fixture)
    ):
        entry.delete()
        return
    if matches(entry.home, entry.filters, instant):
        if now() < entry.expires:
            audit(None, NOTICE, entry, owner)
        entry.delete()
        return
    entry.next_check = instant + sec(25)
    entry.save(update_fields=["next_check"])


def poll():
    instant = now()
    WaitEntry.objects.filter(expires__lte=instant).delete()
    due = WaitEntry.objects.filter(next_check__lte=instant).order_by("next_check", "pk")
    for pk in list(due.values_list("pk", flat=True)[:100]):
        check(pk)
