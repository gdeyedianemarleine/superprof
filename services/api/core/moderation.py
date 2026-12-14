"""Modération des avis de séance, avec réexamen unique par l'assistance."""

from django.db import transaction
from django.db.models import Q

from .common import audit, clean, one, require
from .models import Account, Booking, ReviewModeration

ROUTES = {
    "reviews/<uuid:id>/report": "POST",
    "reviews/<uuid:id>/appeal": "POST",
    "admin/reviews": "GET",
    "admin/reviews/<uuid:id>": "POST",
}
REPORTED = "Signalé"
HIDDEN = "Masqué"
APPEAL = "Réexamen"
RESTORED = "Rétabli"
CONFIRMED = "Masquage confirmé"


def summary(case, *, author):
    return dict(
        id=case.pk,
        state=case.state,
        version=case.version,
        decision=(case.final_decision or case.decision) if author else "",
    )


def review_fields(booking, parent, blocked):
    case = getattr(booking, "moderation", None)
    visible = parent or (
        not blocked
        and booking.state == "Terminée"
        and (not case or case.state == RESTORED)
    )
    return dict(
        review=booking.review if visible else "",
        moderation=summary(case, author=parent) if case else None,
    )


def check_version(obj, data):
    require(type(data.get("version")) is int)
    require(data["version"] == obj.version, "Données modifiées, actualisez.", 409)


def report(identifier, actor, data):
    booking = one(Booking.objects.select_for_update(), pk=identifier, tutor=actor)
    check_version(booking, data)
    require(
        booking.state == "Terminée"
        and booking.rating
        and not hasattr(booking, "moderation"),
        "Avis absent ou déjà traité.",
        409,
    )
    reason = clean(data["reason"], 500)
    agent = (
        Account.objects.filter(active=True, roles__contains=["support"])
        .exclude(pk__in=[booking.tutor_id, booking.quote.parent_id])
        .order_by("pk")
        .first()
    )
    case = ReviewModeration.objects.create(booking=booking, agent=agent, reason=reason)
    audit(actor, "Avis signalé", case, agent)
    return summary(case, author=False)


@transaction.atomic
def assign_pending():
    """Reprendre les signalements en quarantaine et dossiers sans agent actif."""
    agents = list(
        Account.objects.filter(active=True, roles__contains=["support"]).order_by("pk")
    )
    if not agents:
        return 0
    waiting = (
        ReviewModeration.objects.filter(state__in=(REPORTED, APPEAL))
        .filter(
            Q(agent__isnull=True)
            | Q(agent__active=False)
            | ~Q(agent__roles__contains=["support"])
        )
        .select_related("booking__quote")
        .select_for_update(of=("self",), skip_locked=True)
        .order_by("created", "pk")
    )
    assigned = 0
    for case in waiting:
        participants = {case.booking.tutor_id, case.booking.quote.parent_id}
        agent = next((u for u in agents if u.pk not in participants), None)
        if not agent:
            continue
        case.agent = agent
        case.version += 1
        case.save(update_fields=["agent", "version"])
        audit(None, "Avis à examiner", case, agent)
        assigned += 1
    return assigned


def handle(r, route, identifier, s, data):
    actor = s.owner
    if route.endswith("/report"):
        require(s.role == "teacher", "Rôle interdit.", 403)
        return report(identifier, actor, data)
    cases = ReviewModeration.objects.select_related("booking")
    if route.endswith("/appeal"):
        require(s.role == "parent", "Rôle interdit.", 403)
        case = one(
            cases.select_for_update(of=("self",)),
            pk=identifier,
            booking__quote__parent=actor,
        )
        check_version(case, data)
        require(case.state == HIDDEN and not case.appeal, "Réexamen indisponible.", 409)
        case.appeal = clean(data["reason"], 500)
        case.state = APPEAL
        audit(actor, "Réexamen demandé", case, case.agent)
    else:
        require(s.role == "support", "Rôle interdit.", 403)
        cases = (
            cases.filter(agent=actor)
            .exclude(booking__tutor=actor)
            .exclude(booking__quote__parent=actor)
        )
        if r.method == "GET":
            return [
                dict(
                    **summary(case, author=True),
                    rating=case.booking.rating,
                    review=case.booking.review,
                    reason=case.reason,
                    appeal=case.appeal
                )
                for case in cases.order_by("-created")
            ]
        case = one(cases.select_for_update(of=("self",)), pk=identifier)
        check_version(case, data)
        require(case.state in (REPORTED, APPEAL), "Décision déjà enregistrée.", 409)
        require(type(data.get("hide")) is bool)
        decision = clean(data["decision"], 500)
        if case.state == APPEAL:
            case.final_decision = decision
            case.state = CONFIRMED if data["hide"] else RESTORED
        else:
            case.decision = decision
            case.state = HIDDEN if data["hide"] else RESTORED
        action = {
            CONFIRMED: CONFIRMED,
            HIDDEN: "Avis masqué",
            RESTORED: "Avis rétabli",
        }[case.state]
        audit(actor, action, case, case.booking.quote.parent)
    case.version += 1
    case.save()
    return summary(case, author=True)
