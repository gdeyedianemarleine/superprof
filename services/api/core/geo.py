from django.contrib.gis.db.models.functions import Distance
from django.contrib.gis.measure import D
from .common import *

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


def candidates(a, h, f, start, t, skip=None):
    live = not f.get("start")
    duration = f["duration"]
    require(
        duration in [60, 90, 120]
        and f["radius"] in [2000, 5000, 10000]
        and f["budget"] >= 0
    )
    if start <= t or (live and start > t + mins(60)):
        return []
    offers = (
        Offer.objects.select_related("subject", "tutor")
        .filter(
            subject__title=f["subject"],
            subject__active=True,
            active=True,
            grade=f["grade"],
            area=h.area,
            tutor__approved=True,
            tutor__active=True,
            durations__contains=[duration],
        )
        .exclude(tutor=a)
    )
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
    if live:
        nearby = Presence.objects.filter(
            expires__gt=t,
            end__gt=t,
            session__expires__gt=t,
            accuracy__gt=0,
            accuracy__lte=150,
            point__dwithin=(h.point, D(m=f["radius"])),
        ).annotate(distance=Distance("point", h.point, spheroid=True))
        positions = {p.tutor_id: p for p in nearby}
        offers = offers.filter(tutor_id__in=positions)
    rows = []
    for o in offers:
        p = positions[o.tutor_id] if live else None
        dist = p.distance.m if p else 0
        price = cost(o, duration)
        if dist > o.radius or price["total"] > f["budget"]:
            continue
        if not available(o.tutor, start, start + mins(duration), t if live else None):
            continue
        item = dict(
            id=str(o.id),
            tutor=str(o.tutor_id),
            name=o.tutor.name,
            bio=o.tutor.bio,
            language=o.tutor.language,
            area=h.area,
            subject=o.subject.title,
            grade=o.grade,
            price=price,
            start=start.isoformat(),
            arrival="Arrivée à confirmer",
            reviews=[],
            count=0,
        )
        if p:
            item.update(
                band=BANDS[sum(dist >= x for x in (1000, 2000, 5000, 10000))],
                age=max(0, int((t - p.measured).total_seconds())),
                expires=p.expires.isoformat(),
                estimated=True,
            )
        rows.append((dist, price["total"], str(o.tutor_id), item))
    return [r[-1] for r in sorted(rows)]


def snapshot(s):
    t = now()
    require(s.expires > t and not s.home.archived, "Recherche expirée.", 410)
    s.version += 1
    s.expires = t + mins(10)
    s.save()
    start = date(s.filters["start"]) if s.filters.get("start") else t + mins(45)
    items = candidates(s.session.owner, s.home, s.filters, start, t)[:20]
    profiles = {item["tutor"]: item for item in items}
    for uid, rating, text in (
        Booking.objects.filter(tutor_id__in=profiles.keys(), rating__isnull=False)
        .order_by("-closed")
        .values_list("tutor_id", "rating", "review")
    ):
        item = profiles[str(uid)]
        item["count"] += 1
        if item["count"] <= 10:
            item["reviews"].append(dict(rating=rating, review=text))
    return dict(
        type="search.snapshot",
        id=str(s.id),
        version=s.version,
        items=items,
        time=t.isoformat(),
    )


def recheck(q, start, skip=None):
    rows = candidates(q.parent, q.home, q.filters, start, now(), skip)
    require(
        any(r["id"] == str(q.offer_id) and r["price"] == q.price for r in rows),
        "Créneau ou tarif modifié. Relancez la recherche.",
        409,
    )
