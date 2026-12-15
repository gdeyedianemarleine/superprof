"""Réponse unique du répétiteur, publiée après contrôle humain."""

import re

from django.db.models import Exists, OuterRef, Q

from . import permissions
from .common import audit, limit, one, require
from .models import Block, Booking
from .moderation import RESTORED, check_version
from .public_text import clean_public, display_public
from .reply_models import ReviewReply
from .ticket_assignment import BOOKING, assigned, initial_agent, reassign

MINE = "me/verified-reviews"
SUBMIT = "reviews/<uuid:id>/reply"
QUEUE = "admin/review-replies"
DECIDE = "admin/review-replies/<uuid:id>"
ROUTES = {MINE: "GET", QUEUE: "GET", SUBMIT: "POST", DECIDE: "POST"}
REASONS = ("Confidentialité", "Propos inadaptés", "Hors sujet")
SIZE = 20


def blocked():
    return Exists(
        Block.objects.filter(
            Q(owner=OuterRef("tutor_id"), target=OuterRef("quote__parent_id"))
            | Q(target=OuterRef("tutor_id"), owner=OuterRef("quote__parent_id"))
        )
    )


def eligible(session):
    return Booking.objects.filter(
        Q(moderation__isnull=True) | Q(moderation__state=RESTORED),
        ~blocked(),
        tutor__fixture=session.owner.fixture,
        quote__parent__fixture=session.owner.fixture,
        state="Terminée",
        rating__range=(1, 5),
    )


def assign_pending():
    return reassign(
        ReviewReply.objects.filter(state="pending"),
        BOOKING,
        "Réponse à examiner",
        permission="reviews",
    )


def describe(b, reply, role):
    visible = reply and (role != "parent" or reply.state == "published")
    subject = b.quote.offer.subject.title
    return dict(
        id=reply.pk if role == "support" else b.pk,
        version=reply.version if role == "support" else b.version,
        at=b.start,
        subject=display_public(subject),
        rating=b.rating,
        review=display_public(b.review),
        state=reply.state if visible else "none",
        text=display_public(reply.text) if visible else "",
        reason=reply.reason if visible and role == "teacher" else "",
    )


def handle(r, route, id, s, data):
    actor = s.owner
    support = route in (QUEUE, DECIDE)
    require(
        (
            s.role == "support"
            if support
            else (
                s.role == "teacher"
                if route == SUBMIT
                else s.role in ("teacher", "parent")
            )
        ),
        "Rôle interdit.",
        403,
    )
    if support:
        permissions.enforce(s, "admin/reviews/<uuid:id>", "POST")
    limit(f"review-replies:{actor.pk}", 60, 60)
    reviews = eligible(s).select_related("quote__offer__subject")
    waiting = assigned(ReviewReply.objects.filter(state="pending"), actor, BOOKING)
    if r.method == "GET":
        params = r.query_params
        page = params.get("page", "1")
        require(
            not data
            and set(params) <= {"page"}
            and len(params.getlist("page")) <= 1
            and re.fullmatch("[1-9][0-9]{0,6}", page)
        )
        page = int(page)
        offset = (page - 1) * SIZE
        if support:
            rows = (
                waiting.filter(booking__in=reviews)
                .select_related("booking__quote__offer__subject")
                .order_by("created", "pk")
            )
        else:
            scope = Q(tutor=actor) if s.role == "teacher" else Q(quote__parent=actor)
            rows = (
                reviews.filter(scope)
                .select_related("review_reply")
                .order_by("-start", "-pk")
            )
        batch = list(rows[offset : offset + SIZE + 1])
        items = [
            (
                describe(item.booking, item, s.role)
                if support
                else describe(item, getattr(item, "review_reply", None), s.role)
            )
            for item in batch[:SIZE]
        ]
        return dict(items=items, page=page, more=len(batch) > SIZE)
    require(not r.query_params)
    if route == SUBMIT:
        require(set(data) == {"text", "version"})
        text = clean_public(data["text"], 400)
        booking = one(reviews.select_for_update(of=("self",)), pk=id, tutor=actor)
        check_version(booking, data)
        require(
            not ReviewReply.objects.filter(booking=booking).exists(),
            "Une réponse existe déjà.",
            409,
        )
        agent = initial_agent(booking, actor, "reviews")
        reply = ReviewReply.objects.create(booking=booking, text=text, agent=agent)
        audit(actor, "Réponse à examiner", reply, agent)
    else:
        require(
            set(data) == {"publish", "reason", "version"}
            and type(data["publish"]) is bool
        )
        publish = data["publish"]
        require(data["reason"] == "" if publish else data["reason"] in REASONS)
        case = one(waiting, pk=id)
        booking = one(reviews.select_for_update(of=("self",)), pk=case.booking_id)
        reply = one(waiting.select_for_update(of=("self",)), pk=id, booking=booking)
        check_version(reply, data)
        if publish:
            clean_public(reply.text, 400)
        reply.state = "published" if publish else "declined"
        reply.reason = data["reason"]
        reply.version += 1
        reply.save(update_fields=["version", "state", "reason"])
        audit(
            actor,
            "Réponse publiée" if publish else "Réponse refusée",
            reply,
            booking.tutor,
        )
        if publish:
            audit(actor, "Réponse à votre avis", reply, booking.quote.parent)
    return dict(state=reply.state)
