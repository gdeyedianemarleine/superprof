"""Demandes reçues par semaine civile en Côte d’Ivoire. Aucune décision automatisée."""

import csv
from datetime import datetime, time, timedelta
from io import StringIO
from zoneinfo import ZoneInfo

from django.db.models import Count, F, Q
from django.db.models.functions import TruncWeek

from .common import audit, limit, now, require
from .lessons import BEFORE, CHECK, DONE, OPEN, REVIEW, RUN
from .models import Booking, Subject
from .public_text import has_contact

ROOT = "admin/demand-report"
ROUTES = {ROOT: "GET"}
ZONE = ZoneInfo("Africa/Abidjan")
PERIODS = ("4", "8", "12")
COLUMNS = {
    "total": "Demandes",
    "pending": "En attente",
    "confirmed": "Confirmées ou en cours",
    "finished": "Terminées",
    "cancelled": "Annulées",
    "declined": "Refusées ou expirées",
    "review": "En revue",
    "other": "Autres",
}
WEEK = timedelta(weeks=1)


def forecast(totals, families):
    if len(totals) < 4 or min(totals) < 1 or sum(totals) < 20 or families < 5:
        return None
    return dict(
        estimate=(sum(totals) * 2 + len(totals)) // (2 * len(totals)),
        low=min(totals),
        high=max(totals),
    )


def export(items, subject):
    buffer = StringIO()
    writer = csv.writer(buffer, delimiter=";")
    writer.writerow(["Semaine du lundi", "Matière", "Période", *COLUMNS.values()])
    # Préfixe fixe pour qu’aucun libellé ne puisse devenir une formule.
    label = f"Matière · {subject}" if subject else "Toutes les matières"
    for row in items:
        writer.writerow(
            [
                row["week"],
                label,
                "Complète" if row["complete"] else "En cours",
                *(row[key] for key in COLUMNS),
            ]
        )
    return buffer.getvalue()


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
    require(
        not d
        and set(params) <= {"weeks", "subject", "export"}
        and all(len(params.getlist(k)) == 1 for k in params)
        and params.get("weeks", "4") in PERIODS
        and ("export" not in params or params["export"] == "csv")
    )
    limit(f"demand-report:{s.owner_id}", 60, 60)
    subjects = [
        value
        for value in Subject.objects.order_by("title").values_list("title", flat=True)
        if value and value.isprintable() and not has_contact(value)
    ]
    stamp = now().astimezone(ZONE)
    monday = stamp.date() - timedelta(days=stamp.weekday())
    boundary = datetime.combine(monday, time.min, tzinfo=ZONE)
    weeks = int(params.get("weeks", "4"))
    start = boundary - weeks * WEEK
    scope = Booking.objects.filter(
        created__gte=start,
        created__lte=stamp,
        tutor__fixture=False,
        quote__parent__fixture=False,
        quote__offer__tutor_id=F("tutor_id"),
        child__owner_id=F("quote__parent_id"),
    )
    subject = params.get("subject")
    if subject is not None:
        require(subject in subjects, "Matière inconnue.")
        scope = scope.filter(quote__offer__subject__title=subject)
    counts = {
        "pending": OPEN,
        "confirmed": BEFORE + [RUN, CHECK],
        "finished": [DONE],
        "cancelled": ["Annulée"],
        "declined": ["Refusée", "Expirée"],
        "review": [REVIEW],
    }
    rows = (
        scope.annotate(monday=TruncWeek("created", tzinfo=ZONE))
        .values("monday")
        .annotate(
            total=Count("pk"),
            **{
                key: Count("pk", filter=Q(state__in=states))
                for key, states in counts.items()
            },
        )
    )
    by_week = {row.pop("monday").date(): row for row in rows}
    items = []
    for n in range(weeks + 1):
        day = start.date() + n * WEEK
        cell = by_week.get(day, dict.fromkeys(["total", *counts], 0))
        cell["other"] = cell["total"] - sum(cell[k] for k in counts)
        items.append(dict(week=day.isoformat(), complete=n < weeks, **cell))
    families = (
        scope.filter(created__lt=boundary).values("quote__parent_id").distinct().count()
    )
    result = dict(
        asOf=stamp,
        weeks=weeks,
        subjects=subjects,
        items=items,
        prediction=forecast([item["total"] for item in items[:-1]], families),
        totals={k: sum(row[k] for row in items[:-1]) for k in COLUMNS},
    )
    if "export" in params:
        result["csv"] = export(items, subject)
        audit(s.owner, "Export agrégé des demandes", s.owner)
    return result
