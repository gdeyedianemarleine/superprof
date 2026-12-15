"""F48. Accord bilatéral sur un nouvel horaire, avec maintien du devis."""

from django.db import transaction

from .common import audit, banned, date, mins, now, require
from .geo import candidates, matches_booking
from .models import Account, Allocation, Child, Offer, Reminder

EVENTS = {
    "propose": "Report proposé",
    "accept": "Report accepté",
    "decline": "Report refusé",
    "withdraw": "Report retiré",
}


def eligible(b, instant):
    return (
        b.state == "Confirmée"
        and not b.closed
        and b.start > instant
        and b.tutor.active
        and b.tutor.approved
        and b.quote.parent.active
        and "teacher" in b.tutor.roles
        and "parent" in b.quote.parent.roles
        and b.tutor.fixture == b.quote.parent.fixture
        and not banned(b.tutor, b.quote.parent)
    )


def status(b, role):
    if not b.reschedule or role not in ("parent", "teacher"):
        return None
    instant = now()
    if not eligible(b, instant) or date(b.reschedule["start"]) <= instant:
        return None
    return {**b.reschedule, "can_reply": role != b.reschedule["author"]}


def check_slot(b, target, instant):
    quote = b.quote
    end = target + mins(quote.price["duration"])
    # Même un cours initialement immédiat est désormais planifié.
    rows = candidates(
        quote.parent,
        quote.home,
        quote.filters | {"start": target.isoformat()},
        target,
        instant,
        skip=b.pk,
        offer_id=quote.offer_id,
    )
    require(
        not quote.home.archived
        and rows
        and rows[0]["tutor"] == str(b.tutor_id)
        and matches_booking(rows[0]["price"], quote.price),
        "Créneau ou tarif indisponible. L’ancien rendez-vous est conservé.",
        409,
    )
    require(
        not Allocation.objects.filter(
            child_id=b.child_id, lesson__overlap=(target, end)
        )
        .exclude(booking=b)
        .exists(),
        "Créneau indisponible. L’ancien rendez-vous est conservé.",
        409,
    )
    return end


def move(b, target):
    # Même ordre de verrouillage que pour une confirmation initiale.
    accounts = {
        a.id: a
        for a in Account.objects.select_for_update(skip_locked=True)
        .filter(pk__in=[b.tutor_id, b.quote.parent_id])
        .order_by("id")
    }
    require(len(accounts) == 2, "Compte en cours de modification, réessayez.", 409)
    b.tutor = accounts[b.tutor_id]
    b.quote.parent = accounts[b.quote.parent_id]
    Child.objects.select_for_update().get(pk=b.child_id, owner=b.quote.parent)
    Offer.objects.select_for_update().get(pk=b.quote.offer_id)
    instant = now()
    require(
        eligible(b, instant) and target > instant, "Report expiré ou indisponible.", 409
    )
    end = check_slot(b, target, instant)
    # Les deux contraintes d’exclusion PostgreSQL s’appliquent à un seul UPDATE.
    changed = Allocation.objects.filter(
        booking=b, child_id=b.child_id, tutor_id=b.tutor_id, reserved__isnull=False
    ).update(lesson=(target, end), reserved=(target - mins(10), end + mins(10)))
    require(changed == 1, "Réservation introuvable.", 409)
    Reminder.objects.filter(booking=b).delete()
    instant = now()
    require(min(b.start, target) > instant, "Report expiré.", 409)
    Reminder.objects.bulk_create(
        [
            Reminder(booking=b, recipient=person, due=target - mins(delay), label=label)
            for delay, label in ((1440, "Cours demain"), (60, "Cours dans une heure"))
            if target - mins(delay) > instant
            for person in (b.tutor, b.quote.parent)
        ]
    )
    b.start = target
    b.pin = ""
    b.pin_end = None
    b.attempts = 0


@transaction.atomic
def handle(r, s, b, d):
    # La vue détient le verrou de la séance et contrôle la clé d’idempotence.
    require(
        (s.role == "parent" and s.owner_id == b.quote.parent_id)
        or (s.role == "teacher" and s.owner_id == b.tutor_id),
        "Accès refusé.",
        403,
    )
    action = d.get("action")
    require(
        isinstance(action, str) and action in EVENTS and type(d.get("version")) is int
    )
    require(
        set(d)
        == (
            {"action", "version", "start"}
            if action == "propose"
            else {"action", "version"}
        )
    )
    require(d["version"] == b.version, "Séance modifiée, actualisez.", 409)
    instant = now()
    require(eligible(b, instant), "Report indisponible.", 409)
    pending = status(b, s.role)
    if action == "propose":
        require(not pending, "Une proposition est déjà en attente.", 409)
        require(isinstance(d["start"], str))
        target = date(d["start"])
        require(
            target > instant and target != b.start, "Choisissez un autre horaire futur."
        )
        check_slot(b, target, instant)
        require(min(b.start, target) > now(), "Report expiré.", 409)
        b.reschedule = {"author": s.role, "start": target.isoformat()}
    else:
        require(
            pending and pending["can_reply"] == (action != "withdraw"),
            "Action indisponible.",
            409,
        )
        if action == "accept":
            move(b, date(pending["start"]))
        b.reschedule = {}
    b.version += 1
    b.save(
        update_fields=["reschedule", "start", "version", "pin", "pin_end", "attempts"]
    )
    audit(s.owner, EVENTS[action], b, b.tutor if s.role == "parent" else b.quote.parent)
    return dict(
        state=b.state,
        version=b.version,
        start=b.start.isoformat(),
        reschedule=status(b, s.role),
    )
