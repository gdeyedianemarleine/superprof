"""Accord bilatéral pour une prolongation gratuite, sans changement du devis."""

from django.db import transaction
from .common import audit, banned, limit, mins, now, one, require
from .geo import available
from .lessons import RUN, visible
from .models import Allocation, LessonExtension

ROOT = "bookings/<uuid:id>/extension"
ROUTES = {ROOT: "GET POST"}
DURATIONS = (5, 10, 15, 30)
ACTIONS = {
    "propose": ("teacher", "pending", "Prolongation gratuite proposée"),
    "withdraw": ("teacher", "withdrawn", "Proposition de prolongation retirée"),
    "decline": ("parent", "declined", "Prolongation refusée"),
    "accept": ("parent", "accepted", "Prolongation gratuite acceptée"),
}


def result(row):
    if not row:
        return dict(version=0, minutes=0, state="none")
    return dict(version=row.version, minutes=row.minutes, state=row.state)


def schedule(booking, minutes, accept):
    # Les contraintes d'exclusion PostgreSQL arbitrent aussi les écritures concurrentes.
    allocation = one(Allocation.objects.select_for_update(), booking=booking)
    extra = mins(minutes)
    end = booking.start + mins(booking.quote.price["duration"])
    require(
        allocation.reserved
        and allocation.lesson.upper == end
        and available(booking.tutor, end, end + extra, None),
        "Plage de prolongation indisponible.",
        409,
    )
    lesson = (allocation.lesson.lower, end + extra)
    reserved = (allocation.reserved.lower, allocation.reserved.upper + extra)
    others = Allocation.objects.exclude(pk=allocation.pk)
    require(
        not others.filter(tutor=booking.tutor, reserved__overlap=reserved).exists()
        and not others.filter(child=booking.child, lesson__overlap=lesson).exists(),
        "Conflit d’horaire. Le créneau initial est conservé.",
        409,
    )
    if accept:
        allocation.lesson = lesson
        allocation.reserved = reserved
        allocation.save(update_fields=["lesson", "reserved"])


@transaction.atomic
def handle(r, p, id, s, d):
    require(not r.query_params)
    require(s.role in ("parent", "teacher"), "Accès réservé aux participants.", 403)
    reading = r.method == "GET"
    query = visible(s).select_related("tutor", "quote__parent")
    booking = one(query if reading else query.select_for_update(), pk=id)
    other = booking.tutor if s.role == "parent" else booking.quote.parent
    require(
        booking.state == RUN
        and not booking.closed
        and booking.tutor.approved
        and other.active
        and not banned(s.owner, other),
        "Prolongation indisponible pour cette séance.",
        409,
    )
    row = LessonExtension.objects.filter(booking=booking).first()
    if reading:
        require(not d)
        return result(row)
    action = d.get("action")
    require(isinstance(action, str) and action in ACTIONS)
    role, state, label = ACTIONS[action]
    require(s.role == role, "Action réservée à l’autre participant.", 403)
    propose = action == "propose"
    require(
        set(d)
        == ({"action", "version", "minutes"} if propose else {"action", "version"})
    )
    require(type(d["version"]) is int)
    require(
        d["version"] == (row.version if row else 0)
        and (
            (not row or row.state in ("declined", "withdrawn"))
            if propose
            else row and row.state == "pending"
        ),
        "Proposition modifiée. Actualisez la séance.",
        409,
    )
    if propose or action == "accept":
        require(
            now() < booking.start + mins(booking.quote.price["duration"]),
            "La durée prévue est écoulée.",
            409,
        )
        minutes = d["minutes"] if propose else row.minutes
        require(type(minutes) is int and minutes in DURATIONS)
        schedule(booking, minutes, action == "accept")
    if propose:
        limit(f"extension:{booking.pk}", 4, 3600)
    if not row:
        row = LessonExtension(booking=booking)
    else:
        row.version += 1
    if propose:
        row.minutes = d["minutes"]
    row.state = state
    row.save()
    audit(s.owner, f"{label} · {row.minutes} min", booking, other)
    return result(row)
