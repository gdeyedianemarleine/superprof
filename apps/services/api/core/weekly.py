"""F47. Quatre propositions distinctes, sans récurrence ni paiement automatiques."""

from datetime import timedelta

from django.db import transaction

from .common import banned, date, limit, mins, now, require
from .geo import candidates, cost
from .lessons import OK, book
from .models import Account, Allocation, Child, Event, Home, Offer, Quote, Subject

WEEKS = 4
WEEKLY_CREATED = "Demande hebdomadaire créée"
CONFLICT = "Créneau modifié. Actualisez les dates avant de confirmer."


def _context(s, b, write):
    q = b.quote
    require(
        s.role == "parent" and q.parent_id == s.owner_id,
        "Accès réservé au parent.",
        403,
    )
    require(
        b.state == OK and not b.closed and b.start > now(),
        "Séance confirmée à venir requise.",
        409,
    )

    def rows(model):
        # L'appelant détient le verrou de la séance. Ne pas attendre les
        # comptes si une suspension les a déjà verrouillés dans l'ordre inverse.
        return (
            model.objects.select_for_update(skip_locked=True)
            if write
            else model.objects.all()
        )

    accounts = (
        rows(Account)
        .filter(active=True, fixture=s.owner.fixture)
        .order_by("pk")
        .in_bulk([s.owner_id, b.tutor_id])
    )
    parent = accounts.get(s.owner_id)
    tutor = accounts.get(b.tutor_id)
    require(
        parent
        and tutor
        and parent != tutor
        and "parent" in parent.roles
        and tutor.approved
        and "teacher" in tutor.roles
        and not banned(parent, tutor),
        "Séance indisponible.",
        409,
    )
    child = (
        rows(Child)
        .filter(pk=b.child_id, owner=parent, grade=q.filters["grade"])
        .first()
    )
    home = (
        rows(Home)
        .filter(pk=q.home_id, owner=parent, archived=False, confirmed=True)
        .first()
    )
    require(
        child and home and q.learner_id in (None, child.pk),
        "Élève ou lieu indisponible.",
        409,
    )
    offer = rows(Offer).filter(pk=q.offer_id, tutor=tutor, active=True).first()
    require(
        offer and rows(Subject).filter(pk=offer.subject_id, active=True).first(),
        "Offre indisponible.",
        409,
    )
    require(
        cost(offer, q.filters["duration"]) == q.price,
        "Tarif modifié. Lancez une nouvelle recherche.",
        409,
    )
    return parent, child, home, offer


def _options(b, parent, child, home, offer):
    t = now()
    times = [b.start + timedelta(weeks=i) for i in range(1, WEEKS + 1)]
    duration = mins(b.quote.price["duration"])
    occupied = list(
        Allocation.objects.filter(
            child=child, lesson__overlap=(times[0], times[-1] + duration)
        ).values_list("lesson", flat=True)
    )
    options = []
    for start in times:
        stamp = start.isoformat()
        # Toujours en mode planifié, même si la séance d'origine était immédiate.
        filters = b.quote.filters | {"start": stamp}
        reason = ""
        if any(
            period.lower < start + duration and start < period.upper
            for period in occupied
        ):
            reason = "L’élève a déjà une séance à cette heure."
        elif not candidates(parent, home, filters, start, t, offer_id=offer.pk):
            reason = "Ce créneau est indisponible."
        options.append(dict(start=stamp, available=not reason, reason=reason))
    return options


@transaction.atomic
def handle(r, s, b, d):
    require(not r.query_params)
    write = r.method == "POST"
    limit(f"weekly:{s.owner_id}", 60, 600)
    parent, child, home, offer = _context(s, b, write)
    source = b.quote
    if not write:
        require(not d)
        return dict(
            version=b.version,
            price=source.price,
            items=_options(b, parent, child, home, offer),
        )

    require(
        set(d) == {"version", "starts", "total"}
        and type(d["version"]) is int
        and type(d["total"]) is int
    )
    require(d["version"] == b.version, "Séance modifiée. Actualisez les dates.", 409)
    starts = d["starts"]
    require(
        isinstance(starts, list)
        and 1 <= len(starts) <= WEEKS
        and all(isinstance(value, str) for value in starts)
        and len(set(starts)) == len(starts),
        "Choisissez entre une et quatre dates distinctes.",
    )
    total = source.price["total"] * len(starts)
    require(total == d["total"], "Vérifiez le total des dates choisies.", 409)
    options = _options(b, parent, child, home, offer)
    chosen = [item for item in options if item["start"] in starts]
    require(len(chosen) == len(starts), "Choisissez uniquement les dates proposées.")
    require(all(item["available"] for item in chosen), CONFLICT, 409)

    items = []
    for item in chosen:
        quote = Quote.objects.create(
            parent=parent,
            learner=child,
            home=home,
            offer=offer,
            origin=source.origin,
            filters=source.filters | {"start": item["start"]},
            start=date(item["start"]),
            price=source.price,
            expires=now() + mins(5),
        )
        # book revalide prix et créneau, crée l'allocation et avertit l'enseignant.
        result = book(parent, dict(quote=quote.pk, child=child.pk))
        # Trace interne de chaque date réellement créée. La séance source et les
        # autres dates proposées ne font pas partie du décompte.
        Event.objects.create(actor=parent, resource=result["id"], action=WEEKLY_CREATED)
        items.append(dict(start=item["start"], **result))
    return dict(items=items, total=total)
