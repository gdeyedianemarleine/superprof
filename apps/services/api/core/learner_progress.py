"""Bilan individuel sur les seules séances attribuées au répétiteur connecté."""

from django.core.paginator import Paginator
from django.db.models import F, Window
from django.db.models.functions import RowNumber, TruncMonth

from .common import audit, limit, now, one, require
from .family_budget import period
from .lessons import BEFORE, RUN, CHECK, DONE, learner_ref
from .models import Block, Booking
from .pedagogy import LEVELS
from .public_text import display_public
from .school import statistics

ROOT = "me/learner-progress"
REPORT = ROOT + "/<uuid:id>"
ROUTES = {ROOT: "GET", REPORT: "GET"}


def assigned(teacher):
    return (
        Booking.objects.filter(
            tutor=teacher,
            tutor__approved=True,
            tutor__active=True,
            quote__parent__active=True,
            quote__parent__fixture=False,
            quote__offer__tutor=teacher,
            child__owner_id=F("quote__parent_id"),
            state__in=BEFORE + [RUN, CHECK, DONE],
        )
        .exclude(
            quote__parent_id__in=Block.objects.filter(owner=teacher).values("target_id")
        )
        .exclude(
            quote__parent_id__in=Block.objects.filter(target=teacher).values("owner_id")
        )
    )


def identity(lesson):
    return dict(
        lesson=lesson.pk,
        learner_ref=learner_ref(lesson, "teacher", False),
        nickname=display_public(lesson.child.nickname),
        grade=display_public(lesson.quote.filters["grade"]),
        subject=display_public(lesson.quote.filters["subject"]),
        state=lesson.state,
        start=lesson.start,
    )


def listing(lessons, params):
    raw = params.get("page", "1")
    require(
        set(params) <= {"page"}
        and len(params.getlist("page")) <= 1
        and raw.isascii()
        and raw.isdigit()
        and len(raw) <= 6
        and int(raw) > 0
    )
    entries = (
        lessons.select_related("child", "quote")
        .only("tutor_id", "state", "start", "child__nickname", "quote__filters")
        .annotate(
            position=Window(
                RowNumber(),
                partition_by=[F("child_id")],
                order_by=[F("start").desc(), F("pk").desc()],
            )
        )
        .filter(position=1)
        .order_by("-start", "-pk")
    )
    page = Paginator(entries, 15).get_page(int(raw))
    return dict(
        page=page.number,
        pages=page.paginator.num_pages,
        items=[identity(b) for b in page],
    )


def observation(level):
    return level if level in LEVELS else "non_observe"


def subjects(rows):
    # Jamais de moyenne issue du carnet privé de la famille ou d'un autre professeur.
    assessments = []
    subjects = {}
    for lesson in rows:
        title = display_public(lesson.quote.filters["subject"])
        item = subjects.setdefault(
            title,
            dict(
                title=title,
                sessions=0,
                minutes=0,
                observations=[],
                average=None,
                change=None,
                scores=0,
            ),
        )
        item["sessions"] += 1
        item["minutes"] += lesson.quote.price["duration"]
        item["observations"].append(
            dict(
                start=lesson.start,
                autonomy=observation(lesson.observation),
                followup=(
                    observation(lesson.followup_result)
                    if lesson.followup_recorded
                    else None
                ),
                strengths=display_public(lesson.report.get("acquis", "")),
                difficulties=display_public(lesson.report.get("difficultés", "")),
                nextStep=display_public(lesson.report.get("suite", "")),
            )
        )
        if lesson.assessment:
            assessments.append(
                dict(
                    source="teacher",
                    subject=title,
                    weight=1,
                    score=lesson.assessment["score"],
                    scale=lesson.assessment["scale"],
                )
            )
    for stats in statistics(assessments):
        subjects[stats["subject"]].update(
            average=stats["average"], change=stats["change"], scores=stats["count"]
        )
    for item in subjects.values():
        item["observations"].reverse()
    return list(subjects.values())


def handle(r, p, id, s, d):
    require(
        s.role == "teacher"
        and s.owner.approved
        and s.sms_verified
        and not s.owner.fixture,
        "Accès réservé au répétiteur vérifié.",
        403,
    )
    require(not d)
    limit(f"learner-progress:{s.owner_id}", 60, 60)
    lessons = assigned(s.owner)
    params = r.query_params
    if p == ROOT:
        return listing(lessons, params)
    require(set(params) <= {"month"} and len(params.getlist("month")) <= 1)
    # Une séance de référence demeure obligatoire à chaque demande de mois.
    anchor = one(
        lessons.select_related("child", "quote").only(
            "tutor_id",
            "state",
            "start",
            "child__nickname",
            "quote__filters",
            "quote__objective",
        ),
        pk=id,
    )
    stamp = now()
    completed = lessons.filter(
        state=DONE,
        child_id=anchor.child_id,
        closed__lte=stamp,
        start__lte=stamp,
    ).exclude(report={})
    months = [
        m.strftime("%Y-%m")
        for m in (
            completed.annotate(month=TruncMonth("start"))
            .values_list("month", flat=True)
            .order_by("-month")
            .distinct()
        )
    ]
    current = stamp.strftime("%Y-%m")
    default = months[0] if months else current
    if current not in months:
        months.insert(0, current)
    month = params.get("month", default)
    require(month in months, "Aucune période accessible.")
    first, end = period(month)
    rows = (
        completed.filter(start__gte=first, start__lt=end)
        .select_related("quote")
        .only(
            "start",
            "observation",
            "followup_result",
            "followup_recorded",
            "report",
            "assessment",
            "quote__filters",
            "quote__price",
        )
        .order_by("start", "pk")
    )
    items = subjects(rows)
    audit(s.owner, "Consultation du bilan mensuel de l’élève", anchor)
    return dict(
        learner=identity(anchor),
        objective=display_public(anchor.quote.objective),
        month=month,
        months=months,
        subjects=items,
    )
