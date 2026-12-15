"""Séries descriptives sur des mois clos, sans extraction de textes libres."""

from django.db.models import Count, F, Q
from django.db.models.functions import TruncMonth

from .common import audit, limit, now, require
from .family_budget import period
from .learning_monitor import MIN_FAMILIES, months
from .models import Booking
from .moderation import RESTORED

ROOT = "admin/quality-insights"
ROUTES = {ROOT: "GET"}


def monthly(rows, groups):
    metrics = {}
    for name, test in groups.items():
        metrics[name] = Count("pk", filter=test)
        for field in ("tutor_id", "quote__parent_id"):
            metrics[name + field] = Count(field, distinct=True, filter=test)
    result = {}
    for row in (
        rows.annotate(month=TruncMonth("closed")).values("month").annotate(**metrics)
    ):
        # Ne jamais rendre le total si un groupe peut être reconstruit par différence.
        if any(
            row[key]
            and min(row[key + "tutor_id"], row[key + "quote__parent_id"]) < MIN_FAMILIES
            for key in groups
        ):
            continue
        result[row["month"].strftime("%Y-%m")] = {key: row[key] for key in groups}
    return result


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and not s.owner.fixture
        and s.sms_verified
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    params = r.query_params
    length = params.get("months", "6")
    require(
        not d
        and set(params) <= {"months"}
        and len(params.getlist("months")) <= 1
        and length in ("3", "6", "12")
    )
    limit(f"quality:{s.owner_id}", 30, 60)
    dates = months(now())[: int(length)]
    rows = Booking.objects.filter(
        closed__gte=period(dates[-1])[0],
        closed__lt=period(dates[0])[1],
        state="Terminée",
        tutor__fixture=False,
        quote__parent__fixture=False,
        child__owner_id=F("quote__parent_id"),
    )
    ratings = monthly(
        rows.filter(
            Q(moderation__isnull=True) | Q(moderation__state=RESTORED),
            rating__range=(1, 5),
        ),
        dict(high=Q(rating__gte=4), other=Q(rating__lt=4)),
    )
    reports = monthly(
        rows.filter(
            report__has_keys=["acquis", "difficultés", "devoirs", "suite", "durée"]
        ),
        dict(
            independent=Q(observation="seul"),
            guided=Q(observation="avec_indice"),
            retry=Q(observation="a_reprendre"),
            unknown=~Q(observation__in=["seul", "avec_indice", "a_reprendre"]),
        ),
    )
    audit(s.owner, "Consultation des tendances pédagogiques", s.owner)
    return dict(
        minimum=MIN_FAMILIES,
        items=[
            dict(month=m, reviews=ratings.get(m), reports=reports.get(m)) for m in dates
        ],
    )
