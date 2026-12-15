"""Indicateurs réservés à une recherche parent autorisée, sans données de famille."""

from datetime import timedelta

from django.db.models import Count, Exists, F, OuterRef, Q

from .models import Booking, Event
from .professional import published_fields
from .professional_models import ProfessionalProfile


def add_qualifications(profiles):
    """Une lecture pour les seuls profils visibles, sans recopier les textes."""
    published = ProfessionalProfile.objects.filter(
        tutor_id__in=profiles.keys(), published=True, tutor__approved=True,
        tutor__active=True
    ).values_list("tutor_id", "encrypted")
    for tutor_id, encrypted in published:
        fields = published_fields(encrypted)
        if fields:
            profiles[str(tutor_id)]["qualifications"] = {
                "degreeListed": bool(fields["degree"].strip()),
                "years": fields["years"],
            }


def _rate(scope, flag):
    sample = scope.aggregate(
        total=Count("pk"),
        households=Count("quote__parent_id", distinct=True),
        successes=Count("pk", filter=Q(**{flag: True})),
    )
    if sample["total"] >= 5 and sample["households"] >= 3:
        return round(100 * sample["successes"] / sample["total"])


def activity_rates(tutor_id, stamp):
    """Seules les traces du répétiteur sur la réservation sont probantes."""
    since = stamp - timedelta(days=90)
    scope = Booking.objects.filter(
        tutor_id=tutor_id,
        tutor__fixture=False,
        quote__offer__tutor_id=tutor_id,
        quote__parent__fixture=False,
        child__owner_id=F("quote__parent_id"),
    ).exclude(quote__parent_id=tutor_id)
    events = Event.objects.filter(
        actor_id=tutor_id, resource=OuterRef("pk"),
        created__gte=OuterRef("created"), created__lte=stamp,
    )
    answers = events.filter(
        Q(action__in=["accept", "counter"]) | Q(action__startswith="refuse · ")
    )
    requests = (
        scope.filter(created__range=(since, stamp))
        .annotate(replied=Exists(answers))
        .filter(Q(replied=True) | (Q(deadline__lte=stamp) & ~Q(cancelled_by="parent")))
    )
    # Le démarrage par code confirme la séance, l'arrivée est déclarative.
    arrivals = events.filter(action="arrive", created__lte=OuterRef("closed"))
    sessions = (
        scope.filter(
            Exists(arrivals),
            Exists(events.filter(action="start", created__lte=OuterRef("closed"))),
            start__range=(since, stamp), state="Terminée", closed__lte=stamp,
        )
        .exclude(online_request="interested")
        .annotate(on_time=Exists(arrivals.filter(created__lte=OuterRef("start"))))
    )
    result = {}
    for key, sample, flag in (
        ("punctuality", sessions, "on_time"),
        ("response", requests, "replied"),
    ):
        value = _rate(sample, flag)
        if value is not None:
            result[key] = value
    return result
