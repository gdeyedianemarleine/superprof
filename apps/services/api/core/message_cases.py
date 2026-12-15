"""Signalement ciblé d’un message entre adultes, distinct du blocage de contact."""

from .ticket_assignment import MESSAGE, assigned, initial_agent, reassign
from .common import audit, banned, clean, one, require
from .models import Message, MessageModeration
from .public_text import display_public
from .moderation import (
    APPEAL,
    CONFIRMED,
    HIDDEN,
    REPORTED,
    RESTORED,
    check_version,
    summary,
)

ROUTES = {
    "messages/cases": "GET",
    "messages/<uuid:id>/report": "POST",
    "messages/<uuid:id>/appeal": "POST",
    "admin/messages": "GET",
    "admin/messages/<uuid:id>": "POST",
}


def thread(booking, actor, instant):
    """La vue contrôle les participants et le blocage avant d’ouvrir le fil."""
    messages = booking.message_set.select_related("moderation").order_by(
        "created", "pk"
    )
    messages.exclude(sender=actor).filter(hidden=False, read=None).update(read=instant)
    items = []
    for message in messages:
        case = getattr(message, "moderation", None)
        mine = message.sender_id == actor.pk
        items.append(
            dict(
                id=message.pk,
                version=message.version,
                mine=mine,
                hidden=message.hidden,
                text="" if message.hidden else display_public(message.text),
                read=message.read,
                created=message.created,
                moderation=summary(case, author=mine) if case else None,
            )
        )
    return items


def check_thread(booking):
    require(
        booking.state != "En revue" and not banned(booking.tutor, booking.quote.parent),
        "Discussion suspendue.",
        403,
    )


def assign_pending():
    return reassign(
        MessageModeration.objects.filter(state__in=(REPORTED, APPEAL)),
        MESSAGE,
        "Message à examiner",
        permission="messages",
    )


def set_hidden(message, hidden):
    if message.hidden != hidden:
        message.hidden = hidden
        message.version += 1
        message.save(update_fields=["hidden", "version"])


def report(identifier, s, data):
    require(s.role in ("parent", "teacher"), "Rôle interdit.", 403)
    messages = Message.objects.select_related("booking__quote").select_for_update(
        of=("self", "booking")
    )
    if s.role == "parent":
        messages = messages.filter(booking__quote__parent=s.owner)
    else:
        messages = messages.filter(booking__tutor=s.owner)
    message = one(messages.exclude(sender=s.owner), pk=identifier)
    booking = message.booking
    check_thread(booking)
    check_version(message, data)
    require(
        not message.hidden and not hasattr(message, "moderation"),
        "Message déjà traité.",
        409,
    )
    agent = initial_agent(booking, message.sender, "messages")
    case = MessageModeration.objects.create(
        message=message, agent=agent, reason=clean(data["reason"], 500)
    )
    set_hidden(message, True)
    audit(s.owner, "Message signalé", case, agent)
    return summary(case, author=False)


def authored(cases, s):
    require(s.role in ("parent", "teacher"), "Rôle interdit.", 403)
    if s.role == "parent":
        cases = cases.filter(message__booking__quote__parent=s.owner)
    else:
        cases = cases.filter(message__booking__tutor=s.owner)
    return cases.filter(message__sender=s.owner)


def appeal(cases, identifier, s, data):
    # Le recours concerne la décision de l’agent et reste indépendant du chat.
    case = one(authored(cases, s).select_for_update(of=("self",)), pk=identifier)
    check_version(case, data)
    require(case.state == HIDDEN and not case.appeal, "Réexamen indisponible.", 409)
    case.appeal = clean(data["reason"], 500)
    case.state = APPEAL
    case.agent = initial_agent(case.message.booking, s.owner, "messages")
    case.version += 1
    case.save()
    audit(s.owner, "Réexamen du message demandé", case, case.agent)
    return summary(case, author=True)


def handle(r, route, identifier, s, data):
    if route.endswith("/report"):
        return report(identifier, s, data)
    cases = MessageModeration.objects.select_related("message__booking__quote")
    if route == "messages/cases":
        return [
            summary(case, author=True)
            for case in authored(cases, s).order_by("-created")
        ]
    if route.endswith("/appeal"):
        return appeal(cases, identifier, s, data)
    require(s.role == "support", "Rôle interdit.", 403)
    cases = assigned(cases, s.owner, MESSAGE)
    if r.method == "GET":
        # Seul le message en cause est présenté, sans identifiant du fil ni identité.
        return [
            dict(
                **summary(case, author=True),
                text=case.message.text,
                reason=case.reason,
                appeal=case.appeal
            )
            for case in cases.order_by("-created")
        ]
    case = one(cases.select_for_update(of=("self", "message")), pk=identifier)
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
    case.version += 1
    case.save()
    # Rétablir le texte ne modifie ni le blocage de contact ni l’état de la séance.
    set_hidden(case.message, case.state != RESTORED)
    action = {
        CONFIRMED: "Masquage de message confirmé",
        HIDDEN: "Message masqué",
        RESTORED: "Message rétabli",
    }[case.state]
    audit(s.owner, action, case, case.message.sender)
    return summary(case, author=True)
