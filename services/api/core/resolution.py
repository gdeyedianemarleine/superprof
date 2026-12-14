"""Clôture des seules séances mises en revue par un signalement de sécurité."""

from uuid import UUID

from django.db import transaction

from .common import audit, clean, now, require
from .lessons import REVIEW, pair_bookings
from .models import Allocation, Block, Event, Reminder, Ticket

CLOSED_BY_SUPPORT = "Clôturée par assistance"
ASSOCIATED = "Séance associée "


def _related_ids(ticket, events):
    # La provenance vient du journal serveur, jamais du motif libre ou du client.
    ids = {ticket.booking_id}
    for action in events.filter(action__startswith=ASSOCIATED).values_list(
        "action", flat=True
    ):
        try:
            ids.add(UUID(action.removeprefix(ASSOCIATED)))
        except ValueError:
            # Une trace illisible ne doit jamais étendre le périmètre du dossier.
            continue
    return ids


@transaction.atomic
def resolve(ticket, actor, data):
    """Appel sous verrou du ticket, avant sa sauvegarde dans la transaction de la vue."""
    if ticket.state != "Clôturé":
        return
    events = Event.objects.filter(resource=ticket.pk, actor_id=ticket.author_id)
    if not events.filter(action="Signalement prioritaire").exists():
        return
    require(
        actor.active and "support" in actor.roles and actor.pk == ticket.agent_id,
        "Dossier non attribué.",
        403,
    )
    ticket.decision = clean(data.get("decision"), 500)
    source = ticket.booking
    first, second = source.quote.parent_id, source.tutor_id
    require(
        ticket.author_id in (first, second)
        and Block.objects.filter(
            owner_id=ticket.author_id,
            target_id=second if ticket.author_id == first else first,
        ).exists(),
        "Signalement à vérifier.",
        409,
    )
    # Une suspension d'un compte relève de sa procédure distincte.
    suspensions = Ticket.objects.filter(
        pk__in=Event.objects.filter(action="Suspension").values("resource")
    ).values("booking_id")
    bookings = (
        pair_bookings(first, second)
        .filter(state=REVIEW, pk__in=_related_ids(ticket, events))
        .exclude(pk__in=suspensions)
        .select_related("quote__parent", "tutor")
        .select_for_update(of=("self",))
        .order_by("pk")
    )
    closed_at = now()
    for booking in bookings:
        Allocation.objects.filter(booking=booking).delete()
        Reminder.objects.filter(booking=booking).delete()
        booking.state = CLOSED_BY_SUPPORT
        booking.closed = closed_at
        booking.version += 1
        booking.meeting = ""
        booking.pin = ""
        booking.pin_end = None
        booking.followup_reminder = False
        booking.save(
            update_fields=[
                "state",
                "closed",
                "version",
                "meeting",
                "pin",
                "pin_end",
                "followup_reminder",
            ]
        )
        for adult in (booking.quote.parent, booking.tutor):
            audit(actor, CLOSED_BY_SUPPORT, booking, adult)
