from itertools import groupby
from bisect import insort
from django.db.models import Avg, OuterRef, Subquery
from django.contrib.gis.db.models.functions import Distance
from django.contrib.gis.measure import D
from django.db.models import BigIntegerField, F, Count, Window
from django.db.models.functions import Cast, RowNumber
from .common import *
from . import coverage
from .profiles import public_name
from .public_text import display_public, has_contact

BANDS = ["Moins de 1 km", "1 à 2 km", "2 à 5 km", "5 à 10 km", "10 km ou plus"]


SORTS = ("subjects", "near", "price_asc", "price_desc", "rating", "relevance", "fresh")
WEIGHTS = [30, 25, 20, 15, 10]


def preferences(data):
    order = data.get("sort", "subjects")
    require(
        order in SORTS and not (data.get("start") and order in ("near", "fresh")),
        "Tri indisponible pour cette recherche.",
    )
    result = {"sort": order} if order != "subjects" else {}
    if "publicName" in data:
        name = clean(data["publicName"], 40)
        require(
            all(c.isalpha() or c in " -’'." for c in name)
            and any(c.isalpha() for c in name)
            and not has_contact(name),
            "Utilisez seulement le nom public du répétiteur.",
        )
        result["publicName"] = name
    if "minRating" in data:
        stars = data["minRating"]
        require(type(stars) is int and 1 <= stars <= 5)
        result["minRating"] = stars
    if "weights" in data:
        weights = data["weights"]
        require(
            order == "relevance"
            and isinstance(weights, list)
            and len(weights) == 5
            and all(type(w) is int and w >= 0 for w in weights)
            and sum(weights) == 100
            and (not data.get("start") or weights[0] < 100),
            "Les cinq pondérations doivent totaliser 100.",
        )
        result["weights"] = weights
    return result


def relevance(item, filters):
    # Use only public bands. A more precise score would expose the private GPS.
    weights = filters.get("weights", WEIGHTS)
    live = "band" in item
    values = [
        1 - BANDS.index(item["band"]) / 4 if live else 0,
        len(item.get("matches", [item])) / len(filters.get("subjects") or [item]),
        1,  # Presence or calendar compatibility is mandatory.
        item["rating"] / 5 if item.get("rating") is not None else 0.5,
        max(0, 1 - item["price"]["total"] / max(filters["budget"], 1)),
    ]
    applicable = sum(weights) if live else sum(weights[1:])
    return round(100 * sum(w * v for w, v in zip(weights, values)) / applicable, 1)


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


def commission_terms():
    import os
    import re

    raw = os.environ.get("MINPROF_COMMISSION_BPS", "")
    return (
        {"commissionBps": int(raw)} if re.fullmatch(r"0|[1-9][0-9]{0,3}", raw) else {}
    )


def cost(o, duration):
    course = (o.hourly * duration + 30) // 60
    return dict(
        **commission_terms(),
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
    if f.get("excludeTutor"):
        offers = offers.exclude(tutor_id=f["excludeTutor"])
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
    sorting = f.get("sort", "subjects") if offer_id is None else "subjects"
    custom = sorting != "subjects"
    ratings = sorting in ("rating", "relevance") or (
        "minRating" in f and offer_id is None
    )
    if ratings:
        reviews = (
            Booking.objects.filter(
                tutor_id=OuterRef("tutor_id"), state="Terminée", rating__isnull=False
            )
            .filter(Q(moderation__isnull=True) | Q(moderation__state="Rétabli"))
            .values("tutor_id")
            .annotate(mean=Avg("rating"))
            .values("mean")
        )
        offers = offers.annotate(stars=Subquery(reviews))
        if f.get("minRating"):
            offers = offers.filter(stars__gte=f["minRating"])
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
        if sorting in ("price_asc", "price_desc"):
            choices.sort(
                key=lambda choice: choice.total_xof, reverse=sorting == "price_desc"
            )
        o = choices[0]
        name = public_name(o.tutor.name)
        if (
            offer_id is None
            and f.get("publicName", "").casefold() not in name.casefold()
        ):
            continue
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
            name=name,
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
        if ratings:
            item["rating"] = float(o.stars) if o.stars is not None else None
        if custom:
            if sorting == "relevance":
                item["score"] = relevance(item, f)
                priority = -item["score"]
            elif sorting == "rating":
                priority = -(item["rating"] or 0)
            elif sorting == "fresh":
                priority = item["age"]
            elif sorting == "near":
                priority = dist
            else:
                priority = price["total"] * (-1 if sorting == "price_desc" else 1)
            # Bound memory while ranking every eligible tutor before pagination.
            insort(
                rows,
                ((priority, -len(choices), dist if live else 0, item["tutor"]), item),
            )
            if page_size and len(rows) > page_size:
                rows.pop()
        else:
            rows.append(item)
            if page_size and len(rows) >= page_size:
                break
    return [item for _, item in rows] if custom else rows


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
    from django.db.models import Case, When, Value
    from .review_replies import blocked
    from .profile_facts import add_qualifications

    add_qualifications(profiles)
    reviews = (
        Booking.objects.filter(
            tutor_id__in=profiles.keys(), rating__isnull=False, state="Terminée"
        )
        .filter(Q(moderation__isnull=True) | Q(moderation__state="Rétabli"))
        .annotate(
            published_reply=Case(
                When(
                    Q(review_reply__state="published") & ~blocked(),
                    then=F("review_reply__text"),
                ),
                default=Value(""),
            ),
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
    for uid, rating, text, count, reply in reviews.values_list(
        "tutor_id", "rating", "review", "total_reviews", "published_reply"
    ):
        item = profiles[str(uid)]
        item["count"] = count
        row = dict(rating=rating, review=display_public(text))
        if reply:
            row["reply"] = display_public(reply)
        item["reviews"].append(row)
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


def matches_booking(current, frozen):
    # Une réservation existante conserve le taux du devis, même après un report.
    return {k: v for k, v in current.items() if k != "commissionBps"} == {
        k: v for k, v in frozen.items() if k != "commissionBps"
    }


def recheck(q, start, skip=None):
    rows = candidates(
        q.parent, q.home, q.filters, start, now(), skip, offer_id=q.offer_id
    )
    require(
        any(
            r["id"] == str(q.offer_id)
            and (
                matches_booking(r["price"], q.price)
                if skip is not None
                else r["price"] == q.price
            )
            for r in rows
        ),
        "Créneau ou tarif modifié. Relancez la recherche.",
        409,
    )
