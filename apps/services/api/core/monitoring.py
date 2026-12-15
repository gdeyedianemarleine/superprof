"""Signaux techniques à durée limitée sans identifiant de personne."""

import logging
from django.core.cache import cache
from django.db.models import Q
from .common import now, mins
from .models import Booking, Presence, Reminder, Search, InboxDelivery

RENEWAL_RUN = "monitor:renewals:v1"
HEARTBEAT = "monitor:cleanup:v1"
STREAM = "monitor:stream-error:v1"
log = logging.getLogger(__name__)


def heartbeat():
    # Appelé après validation de la transaction uniquement.
    cache.set(HEARTBEAT, True, 120)


def stream_failure():
    log.error("MINPROF interruption du flux de recherche")
    try:
        cache.set(STREAM, True, 300)
    except Exception:
        log.error("MINPROF supervision du flux indisponible")


def signals(fixture=None):
    cutoff = now() - mins(2)
    bookings = Booking.objects.filter(
        state__in=["En attente", "Contre-proposition"], deadline__lt=cutoff
    )
    reminders = Reminder.objects.filter(due__lt=cutoff)
    presence = Presence.objects.filter(Q(expires__lt=cutoff) | Q(end__lt=cutoff))
    searches = Search.objects.filter(expires__lt=cutoff)
    if fixture is not None:
        bookings = bookings.filter(
            quote__parent__fixture=fixture, tutor__fixture=fixture
        )
        reminders = reminders.filter(recipient__fixture=fixture)
        presence = presence.filter(tutor__fixture=fixture)
        searches = searches.filter(session__owner__fixture=fixture)
    try:
        data = cache.get_many([HEARTBEAT, STREAM])
    except Exception:
        alerts = ["cache"]
    else:
        alerts = [] if data.get(HEARTBEAT) else ["worker"]
        if data.get(STREAM):
            alerts.append("stream")
    if bookings.exists():
        alerts.append("bookings")
    if reminders.exists():
        alerts.append("reminders")
    if presence.exists() or searches.exists():
        alerts.append("expiry")
    stalled = InboxDelivery.objects.filter(Q(due=None) | Q(due__lt=cutoff))
    if fixture is not None:
        stalled = stalled.filter(event__recipient__fixture=fixture)
    if stalled.exists():
        alerts.append("inbox")
    return alerts
