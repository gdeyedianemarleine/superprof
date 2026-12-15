"""Bilans mensuels agrégés de séances validées. Aucun dossier individuel."""

from datetime import timedelta
from django.db.models import Count, F, Q

from .common import audit, limit, now, require
from .family_budget import period
from .models import Booking

ROOT = "admin/learning-monitor"
ROUTES = {ROOT: "GET"}
MIN_FAMILIES = 5
OBSERVED = ("a_reprendre", "avec_indice", "seul")


def months(stamp):
    """Abidjan est à UTC+0. Ne jamais accepter deux fenêtres qui se chevauchent."""
    result = []
    start = stamp.replace(day=1)
    for _ in range(12):
        start = (start - timedelta(days=1)).replace(day=1)
        result.append(start.strftime("%Y-%m"))
    return result


def counts(start, stop):
    rows = Booking.objects.filter(
        state="Terminée",
        closed__gte=start,
        closed__lt=stop,
        tutor__fixture=False,
        quote__parent__fixture=False,
        child__owner_id=F("quote__parent_id"),
        report__has_keys=["acquis", "difficultés", "devoirs", "suite", "durée"],
    )
    # La même activité est comparée après au moins sept jours. Les résultats
    # hors fenêtre ne modifient pas une série déjà publiée.
    comparable = Q(
        observation__in=OBSERVED,
        followup_result__in=OBSERVED,
        followup_at__gte=F("closed") + timedelta(days=7),
        followup_recorded__gte=F("followup_at"),
        followup_recorded__lt=stop + timedelta(days=7),
    )
    up = Q(observation="a_reprendre", followup_result__in=OBSERVED[1:]) | Q(
        observation="avec_indice", followup_result="seul"
    )
    equal = Q(observation=F("followup_result"))
    # Comptage distinct des familles pour ne pas confondre de nombreuses
    # séances ou une fratrie nombreuse avec un effectif suffisant.
    metrics = dict(
        reports=Count("pk"),
        families=Count("quote__parent_id", distinct=True),
        learners=Count("child_id", distinct=True),
    )
    for key, condition in {
        "independent": Q(observation="seul"),
        "guided": Q(observation="avec_indice"),
        "retry": Q(observation="a_reprendre"),
        "unobserved": ~Q(observation__in=OBSERVED),
        "higher": comparable & up,
        "stable": comparable & equal,
        "lower": comparable & ~up & ~equal,
        "unpaired": ~comparable,
    }.items():
        metrics[key] = Count("pk", filter=condition)
        metrics[key + "_families"] = Count(
            "quote__parent_id", distinct=True, filter=condition
        )
    return rows.aggregate(**metrics)


def distribution(values, keys):
    # Masquer la série entière si une cellule non vide est trop petite.
    # Sinon le total et les autres cellules permettraient de la déduire.
    if any(0 < values[key + "_families"] < MIN_FAMILIES for key in keys):
        return None
    return {key: values[key] for key in keys}


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and s.sms_verified
        and not s.owner.fixture
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    stamp = now()
    options = months(stamp)
    params = r.query_params
    month = params.get("month", options[0])
    require(
        not d
        and set(params) <= {"month"}
        and len(params.getlist("month")) <= 1
        and month in options,
        "Sélectionnez un des douze derniers mois terminés.",
    )
    limit(f"learning-monitor:{s.owner_id}", 30, 60)
    start, stop = period(month)
    ready = stamp >= stop + timedelta(days=7)
    values = counts(start, stop)
    visible = values["families"] >= MIN_FAMILIES
    audit(s.owner, "Consultation des statistiques pédagogiques", s.owner)
    return dict(
        month=month,
        months=options,
        minimum=MIN_FAMILIES,
        progressReady=ready,
        records=(
            {key: values[key] for key in ("reports", "learners", "families")}
            if visible
            else None
        ),
        diagnostics=(
            distribution(values, ("independent", "guided", "retry", "unobserved"))
            if visible
            else None
        ),
        progress=(
            distribution(values, ("higher", "stable", "lower", "unpaired"))
            if visible and ready
            else None
        ),
    )
