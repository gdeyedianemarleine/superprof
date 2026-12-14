"""Affecter les dossiers à une assistance extérieure à la séance."""

from django.db import transaction
from django.db.models import F, Q

from .common import audit
from .models import Account, Ticket


def staff():
    return Account.objects.filter(active=True, roles__contains=["support"]).order_by(
        "pk"
    )


def excluded(booking, author_id):
    return {author_id, booking.tutor_id, booking.quote.parent_id}


def initial_agent(booking, author):
    return staff().exclude(pk__in=excluded(booking, author.pk)).first()


@transaction.atomic
def assign_tickets():
    waiting = (
        Ticket.objects.exclude(state="Clôturé")
        .filter(
            Q(agent__isnull=True)
            | Q(agent__active=False)
            | ~Q(agent__roles__contains=["support"])
            | Q(agent_id=F("booking__tutor_id"))
            | Q(agent_id=F("booking__quote__parent_id"))
            | Q(agent_id=F("author_id"))
        )
        .select_related("booking__quote")
        .select_for_update(of=("self",), skip_locked=True)
        .order_by("created", "pk")
    )
    # Au plus trois comptes exclus par dossier.
    agents = list(staff()[:4])
    count = 0
    for ticket in waiting:
        conflicts = excluded(ticket.booking, ticket.author_id)
        agent = next((user for user in agents if user.pk not in conflicts), None)
        if not agent and not ticket.agent_id:
            continue
        ticket.agent = agent
        ticket.version += 1
        ticket.save(update_fields=["agent", "version"])
        if agent:
            count += 1
            audit(None, "Dossier à examiner", ticket, agent)
        else:
            audit(None, "Dossier en attente d’affectation", ticket)
    return count
