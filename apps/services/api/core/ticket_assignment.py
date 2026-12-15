"""Affecter les dossiers à une assistance extérieure et du même environnement."""

from django.db import transaction
from django.db.models import F, Q

from .common import audit
from .models import Account, Ticket

INTERNAL_ROLES = ["support", "admin", "verifier"]
BOOKING = ("booking__tutor", "booking__quote__parent")
MESSAGE = (
    "message__sender",
    "message__booking__tutor",
    "message__booking__quote__parent",
)


def staff(fixture, permission="tickets"):
    accounts = Account.objects.filter(
        active=True, fixture=fixture, roles__contains=["support"]
    )
    if not fixture:
        accounts = accounts.filter(roles__contained_by=INTERNAL_ROLES)
    return accounts.exclude(restrictions__denied__contains=[permission]).order_by("pk")


def initial_agent(booking, author, permission="tickets"):
    if not (booking.tutor.fixture == booking.quote.parent.fixture == author.fixture):
        return None
    return (
        staff(author.fixture, permission)
        .exclude(pk__in=[author.pk, booking.tutor_id, booking.quote.parent_id])
        .first()
    )


def assigned(cases, agent, participants):
    scoped = cases.filter(agent=agent)
    for role in participants:
        scoped = scoped.filter(**{role + "__fixture": agent.fixture}).exclude(
            **{role: agent}
        )
    return scoped


@transaction.atomic
def reassign(cases, participants, label, permission="tickets"):
    """Réparer les affectations anciennes, y compris lorsque personne n’est disponible."""
    invalid = (
        Q(agent__isnull=True)
        | Q(agent__restrictions__denied__contains=[permission])
        | Q(agent__active=False)
        | ~Q(agent__roles__contains=["support"])
        | (Q(agent__fixture=False) & ~Q(agent__roles__contained_by=INTERNAL_ROLES))
    )
    fields = []
    for role in participants:
        invalid |= Q(agent_id=F(role + "_id")) | ~Q(
            agent__fixture=F(role + "__fixture")
        )
        fields.extend([role + "_id", role + "__fixture"])
    waiting = (
        cases.filter(invalid)
        .select_for_update(of=("self",), skip_locked=True)
        .order_by("created", "pk")
        .values_list("pk", "agent_id", *fields)
    )
    pools = {}
    count = 0
    for pk, previous, *values in waiting:
        conflicts = set(values[::2])
        scopes = set(values[1::2])
        agent = None
        if len(scopes) == 1:
            scope = scopes.pop()
            if scope not in pools:
                pools[scope] = list(staff(scope, permission)[: len(participants) + 1])
            agent = next(
                (user for user in pools[scope] if user.pk not in conflicts), None
            )
        if not agent and not previous:
            continue
        cases.model.objects.filter(pk=pk).update(agent=agent, version=F("version") + 1)
        audit(
            None,
            label if agent else "Dossier en attente d’affectation",
            cases.model(pk=pk),
            agent,
        )
        if agent:
            count += 1
    return count


def assign_tickets():
    return reassign(
        Ticket.objects.exclude(state="Clôturé"),
        BOOKING + ("author",),
        "Dossier à examiner",
    )
