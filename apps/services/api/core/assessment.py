"""Progression pédagogique confidentielle, par élève, matière et barème."""

from decimal import Decimal

from .common import audit, banned, require
from .models import Block, Booking
from .public_text import clean_public, display_public

SCALES = (10, 20, 100)
DONE = "Terminée"


def record(s, booking, data):
    require(s.role == "teacher", "Seul le répétiteur peut évaluer cette séance.", 403)
    require(set(data) == {"version", "score", "scale", "comment"})
    require(type(data["version"]) is int)
    require(booking.version == data["version"], "Séance modifiée. Actualisez.", 409)
    require(not booking.assessment, "Cette séance a déjà une évaluation.", 409)
    score, scale = data["score"], data["scale"]
    require(
        type(scale) is int and scale in SCALES,
        "Choisissez un barème sur 10, 20 ou 100.",
    )
    require(
        type(score) in (int, float)
        and 0 <= score <= scale
        and Decimal(str(score)).as_tuple().exponent >= -2,
        "Vérifiez la note et utilisez au plus deux décimales.",
    )
    booking.assessment = dict(
        score=score, scale=scale, comment=clean_public(data["comment"], 400)
    )
    booking.version += 1
    booking.save(update_fields=["assessment", "version"])
    audit(s.owner, "Évaluation pédagogique enregistrée", booking, booking.quote.parent)
    # Le reçu d’idempotence ne contient aucune donnée pédagogique.
    return dict(version=booking.version, recorded=True)


def history(s, booking, subject):
    parent_id = booking.quote.parent_id
    lessons = Booking.objects.filter(
        state=DONE,
        child_id=booking.child_id,
        quote__parent_id=parent_id,
        quote__filters__subject=subject,
        tutor__fixture=s.owner.fixture,
    ).exclude(assessment={})
    if s.role == "teacher":
        lessons = lessons.filter(tutor_id=s.owner_id)
    else:
        # Une autre séance de l’élève ne doit pas contourner un blocage.
        lessons = lessons.exclude(
            tutor_id__in=Block.objects.filter(owner_id=parent_id).values("target_id")
        ).exclude(
            tutor_id__in=Block.objects.filter(target_id=parent_id).values("owner_id")
        )
    previous = {}
    current = None
    rows = []
    for pk, start, item in lessons.order_by("start", "pk").values_list(
        "pk", "start", "assessment"
    ):
        scale = item["scale"]
        score = Decimal(str(item["score"]))
        last = previous.get(scale)
        row = dict(
            date=start.isoformat(),
            score=item["score"],
            scale=scale,
            comment=display_public(item["comment"]),
            delta=float(score - last) if last is not None else None,
        )
        previous[scale] = score
        if pk == booking.pk:
            current = row
        rows.append(row)
    return dict(
        subject=subject,
        version=booking.version,
        can_record=s.role == "teacher" and not booking.assessment,
        current=current,
        history=rows,
    )


def handle(r, s, b, d):
    # La vue verrouille la réservation et la limite aux participants du pilote.
    require(
        (s.role == "parent" and b.quote.parent_id == s.owner_id)
        or (s.role == "teacher" and b.tutor_id == s.owner_id),
        "Séance introuvable.",
        404,
    )
    require(not banned(b.tutor, b.quote.parent), "Contact suspendu.", 403)
    require(b.state == DONE, "La séance doit être terminée.", 409)
    if r.method == "POST":
        return record(s, b, d)
    return history(s, b, b.quote.filters["subject"])
