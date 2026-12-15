from itertools import groupby
from django.contrib.gis.db.models.functions import Distance
from django.contrib.gis.measure import D
from django.db.models import BigIntegerField, F, Count, Window
from django.db.models.functions import Cast, RowNumber
from .common import *
from . import coverage
from .profiles import public_name
from .public_text import display_public, has_contact

BANDS = ["Moins de 1 km", "1 à 2 km", "2 à 5 km", "5 à 10 km", "10 km ou plus"]


def update(p, d, t):
    stamp = date(d["measured"])
    accuracy = float(d["accuracy"])
    require(p.end > t and d["seq"] > p.seq, "Session ou mesure périmée.", 409)
    require(
        0 < accuracy <= 150 and -5 <= (t - stamp).total_seconds() <= 45,
        "Signal imprécis ou périmé.",
    )
    if p.measured:
        require(
            stamp > p.measured and stamp - p.measured >= sec(10),
            "Mesure trop rapprochée.",
        )
    p.measured, p.accuracy, p.seq, p.point = stamp, accuracy, d["seq"], point(d)
    p.expires = min(stamp + sec(90), p.end)
    p.save()
    return {"expires": p.expires}


def cost(o, duration):
    course = (o.hourly * duration + 30) // 60
    return dict(
        hourly=o.hourly,
        course=course,
        travel=o.travel,
        total=course + o.travel,
        fee=0,
        discount=0,
        rule=1,
        offer_version=o.version,
        duration=duration,
    )


def available(tutor, start, end, immediate):
    calendar = tutor.calendar

    def fits(a, b):
        ranges = calendar.get(a.date().isoformat(), calendar.get(str(a.weekday()), []))
        if b.date() != a.date():
            midnight = b.replace(hour=0, minute=0, second=0, microsecond=0)
            return any(
                x <= a.hour * 60 + a.minute and y == 1440 for x, y in ranges
            ) and (b == midnight or fits(midnight, b))
        minute = a.hour * 60 + a.minute + a.second / 60
        return any(
            x <= minute and minute + (b - a).total_seconds() / 60 <= y
            for x, y in ranges
        )

    if not fits(start, end) or (immediate and not fits(immediate, immediate + sec(1))):
        return False
    return True


def candidates(a, h, f, start, t, skip=None, *, page_size=None, offer_id=None):
    from django.db.models import Exists
    from .models import ServiceZone

    live = not f.get("start")
    duration = f["duration"]
    require(
        duration in [60, 90, 120]
        and f["radius"] in [2000, 5000, 10000]
        and f["budget"] >= 0
    )
    if start <= t or (live and start > t + mins(60)):
        return []
    subjects = f.get("subjects") or [f["subject"]]
    offers = (
        Offer.objects.select_related("subject", "tutor")
        .filter(
            subject__title__in=subjects,
            active=True,
            grade=f["grade"],
            area=h.area,
            tutor__roles__contains=["teacher"],
            tutor__approved=True,
            tutor__fixture=a.fixture,
            tutor__active=True,
            durations__contains=[duration],
        )
        .exclude(tutor=a)
    )
    if settings.EXTERNAL:
        offers = offers.filter(tutor__fixture=False)
    # Une demande déjà envoyée garde son offre lorsque la matière est retirée
    # du catalogue. Seul recheck fournit l'identifiant de la séance à exclure.
    if skip is None:
        offers = offers.filter(subject__active=True)
        if h.area not in settings.CITY.centers:
            offers = offers.filter(
                Exists(
                    ServiceZone.objects.filter(
                        fixture=a.fixture, active=True, label=h.area
                    )
                )
            )
    if offer_id is not None:
        offers = offers.filter(pk=offer_id)
    # PostgreSQL integer division implements the same half-up rule as cost().
    total = (Cast("hourly", BigIntegerField()) * duration + 30) / 60 + F("travel")
    offers = offers.annotate(total_xof=total).filter(total_xof__lte=f["budget"])
    conflicts = Allocation.objects.exclude(booking_id=skip).filter(
        reserved__overlap=(t if live else start - mins(10), start + mins(duration + 10))
    )
    offers = (
        offers.exclude(tutor_id__in=conflicts.values("tutor_id"))
        .exclude(tutor_id__in=Block.objects.filter(owner=a).values("target_id"))
        .exclude(tutor_id__in=Block.objects.filter(target=a).values("owner_id"))
    )
    if f.get("language"):
        offers = offers.filter(tutor__language__icontains=f["language"])
    order = ["total_xof", "tutor_id", "id"]
    if live:
        # Join the unique current point. Avoid converting geography to GEOS
        # in Python and never project raw positions into result records.
        offers = (
            offers.filter(
                tutor__presence__expires__gt=t,
                tutor__presence__end__gt=t,
                tutor__presence__session__expires__gt=t,
                tutor__presence__accuracy__gt=0,
                tutor__presence__accuracy__lte=150,
                tutor__presence__point__dwithin=(h.point, D(m=f["radius"])),
            )
            .annotate(
                distance=Distance("tutor__presence__point", h.point, spheroid=True),
                measured=F("tutor__presence__measured"),
                expires=F("tutor__presence__expires"),
            )
            .filter(distance__lte=F("radius"))
        )
        order.insert(0, "distance")
    if len(subjects) > 1:
        # Unique active offer per tutor, grade, area and subject. Calendar and
        # language are shared by every offer in a group. Count after filtering.
        offers = offers.annotate(
            matched_count=Window(Count("id"), partition_by=F("tutor_id"))
        )
        order = ["-matched_count"] + (["distance"] if live else []) + ["tutor_id"]
    rows = []
    # Do not LIMIT before checking calendar exceptions. Fetch ordered batches.
    offers = offers.only(
        "id",
        "hourly",
        "travel",
        "version",
        "grade",
        "subject__title",
        "tutor__calendar",
        "tutor__name",
        "tutor__bio",
        "tutor__language",
    )
    ranked = offers.order_by(*order).iterator(chunk_size=32)
    for _, group in groupby(ranked, key=lambda offer: offer.tutor_id):
        choices = sorted(group, key=lambda offer: subjects.index(offer.subject.title))
        o = choices[0]
        if has_contact(o.grade) or (
            f.get("language") and has_contact(o.tutor.language)
        ):
            continue
        price = cost(o, duration)
        if not available(o.tutor, start, start + mins(duration), t if live else None):
            continue
        item = dict(
            id=str(o.id),
            tutor=str(o.tutor_id),
            name=public_name(o.tutor.name),
            bio=display_public(o.tutor.bio),
            language=display_public(o.tutor.language),
            area=h.area,
            subject=o.subject.title,
            grade=o.grade,
            price=price,
            start=start.isoformat(),
            arrival="Arrivée à confirmer",
            reviews=[],
            count=0,
        )
        if len(subjects) > 1:
            item["matches"] = [
                dict(
                    id=str(choice.pk),
                    subject=choice.subject.title,
                    price=cost(choice, duration),
                )
                for choice in choices
            ]
        if live:
            dist = o.distance.m
            item.update(
                band=BANDS[sum(dist >= x for x in (1000, 2000, 5000, 10000))],
                age=max(0, int((t - o.measured).total_seconds())),
                expires=o.expires.isoformat(),
                estimated=True,
            )
        rows.append(item)
        if page_size and len(rows) >= page_size:
            break
    return rows


def visible_offer(items, offer_id):
    """Locate a subject-specific offer within the ranked tutor page."""
    for item in items:
        for choice in item.get("matches", [item]):
            if choice["id"] == offer_id:
                return item | choice
    return None


def group_zones(items, area):
    """Partition only visible offers, using their already public distance bands."""
    if not items:
        return []
    near = [item for item in items if item.get("band") in BANDS[:2]]
    middle = [item for item in items if item.get("band") == BANDS[2]]
    far = [item for item in items if item.get("band") in BANDS[3:]]
    # Never split a sector if doing so would isolate a single tutor.
    groups = []
    if len(near) + len(middle) + len(far) == len(items):
        if min(len(near), len(middle), len(far)) >= 2:
            groups = [
                ("near", "Moins de 2 km", near),
                ("middle", "2 à 5 km", middle),
                ("far", "5 km et plus", far),
            ]
        elif len(near) >= 2 and len(middle) + len(far) >= 2:
            groups = [
                ("near", "Moins de 2 km", near),
                ("outer", "2 km et plus", middle + far),
            ]
        elif len(near) + len(middle) >= 2 and len(far) >= 2:
            groups = [
                ("inner", "Moins de 5 km", near + middle),
                ("far", "5 km et plus", far),
            ]
    if not groups:
        prefix = "Secteur d’" if area[:1].lower() in "aeiouyéèêôï" else "Secteur de "
        groups = [("sector", prefix + area, items)]
    zones = []
    for key, label, members in groups:
        for item in members:
            item["zone"] = key
        zones.append(dict(id=key, label=label, count=len(members)))
    return zones


def snapshot(s, *, renew=True):
    t = now()
    require(s.expires > t and not s.home.archived, "Recherche expirée.", 410)
    s.version += 1
    if renew:
        s.expires = t + mins(10)
    s.save(update_fields=["version", "expires"] if renew else ["version"])
    start = date(s.filters["start"]) if s.filters.get("start") else t + mins(45)
    items = candidates(s.session.owner, s.home, s.filters, start, t, page_size=20)
    profiles = {item["tutor"]: item for item in items}
    reviews = (
        Booking.objects.filter(
            tutor_id__in=profiles.keys(), rating__isnull=False, state="Terminée"
        )
        .filter(Q(moderation__isnull=True) | Q(moderation__state="Rétabli"))
        .annotate(
            total_reviews=Window(Count("id"), partition_by=F("tutor_id")),
            review_number=Window(
                RowNumber(),
                partition_by=F("tutor_id"),
                order_by=[F("closed").desc(), F("id").desc()],
            ),
        )
        .filter(review_number__lte=10)
        .order_by("tutor_id", "review_number")
    )
    for uid, rating, text, count in reviews.values_list(
        "tutor_id", "rating", "review", "total_reviews"
    ):
        item = profiles[str(uid)]
        item["count"] = count
        item["reviews"].append(dict(rating=rating, review=display_public(text)))
    zones = group_zones(items, s.home.area)
    if s.version == 2 and renew:
        found = {
            match["subject"] for item in items for match in item.get("matches", [item])
        }
        for title in sorted(s.filters.get("subjects") or [s.filters["subject"]]):
            coverage.record(s, title in found, subject=title)
    return dict(
        type="search.snapshot",
        zones=zones,
        id=str(s.id),
        version=s.version,
        items=items,
        time=t.isoformat(),
    )


def recheck(q, start, skip=None):
    rows = candidates(
        q.parent, q.home, q.filters, start, now(), skip, offer_id=q.offer_id
    )
    require(
        any(r["id"] == str(q.offer_id) and r["price"] == q.price for r in rows),
        "Créneau ou tarif modifié. Relancez la recherche.",
        409,
    )
