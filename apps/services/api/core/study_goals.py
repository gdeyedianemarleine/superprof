"""Bilan mensuel par matière et intervenant, sur accord explicite du foyer."""

import csv
import io
import re
from datetime import timedelta

from django.core.paginator import Paginator
from django.db.models import Exists, F, OuterRef, Subquery

from .common import audit, banned, limit, now, one, open_box, require, seal
from .family_budget import period
from .models import Block, Booking, Child
from .profiles import public_name
from .public_text import clean_public, display_public
from .study_models import StudyGoal

ROOT = "me/study-goals"
ROUTES = {ROOT: "GET", ROOT + "/<uuid:id>": "POST"}
LEVELS = ("À travailler", "En cours", "Acquis")
EXAMS = ("Aucun", "CEPE", "BEPC", "Baccalauréat", "Contrôle", "Concours")
FIELDS = {"objective", "chapter", "skill", "exam", "level"}


def months():
    today = now().date().replace(day=1)
    dates = [today, (today + timedelta(days=32)).replace(day=1)]
    previous = today
    for _ in range(5):
        previous = (previous - timedelta(days=1)).replace(day=1)
        dates.append(previous)
    return [d.strftime("%Y-%m") for d in dates]


def lessons(s):
    parent = s.role == "parent"
    owned = {"quote__parent_id": s.owner_id} if parent else {"tutor_id": s.owner_id}
    rows = Booking.objects.filter(
        state="Terminée",
        closed__lte=now(),
        child__owner_id=F("quote__parent_id"),
        tutor__fixture=False,
        quote__parent__fixture=False,
        quote__offer__tutor_id=F("tutor_id"),
        **owned,
    )
    if not parent:
        rows = (
            rows.filter(quote__parent__active=True)
            .exclude(
                quote__parent_id__in=Block.objects.filter(owner=s.owner).values(
                    "target_id"
                )
            )
            .exclude(
                quote__parent_id__in=Block.objects.filter(target=s.owner).values(
                    "owner_id"
                )
            )
        )
    return rows.select_related(
        "child", "quote__parent", "quote__offer__subject", "tutor"
    )


def scope(child, tutor, subject, month):
    return dict(child_id=child, tutor_id=tutor, subject_id=subject, month=month)


def summary(b, plan, parent):
    return dict(
        lesson=b.pk,
        at=b.start,
        learner=display_public(b.child.nickname),
        tutor=public_name(b.tutor.name),
        subject=display_public(b.quote.offer.subject.title),
        version=plan.version if plan else 0,
        shared=bool(plan and plan.shared),
        canExport=bool(plan and plan.payload and (parent or plan.export_allowed)),
        exportAllowed=bool(plan and plan.export_allowed),
        extra=plan.extra if plan else "none",
        fields=open_box(plan.payload) if plan and plan.payload else None,
    )


def listing(s, params, parent, dates):
    require(
        set(params) <= {"month", "page"}
        and all(len(params.getlist(k)) == 1 for k in params)
    )
    month = params.get("month", dates[0])
    page = params.get("page", "1")
    require(month in dates and re.fullmatch("[1-9][0-9]{0,5}", page))
    start = period(month)[0].date()
    plans = StudyGoal.objects.filter(
        **scope(
            OuterRef("child_id"),
            OuterRef("tutor_id"),
            OuterRef("quote__offer__subject_id"),
            start,
        )
    )
    rows = lessons(s)
    if not parent:
        rows = rows.filter(Exists(plans.filter(shared=True)))
    elif month not in dates[:2]:
        rows = rows.filter(Exists(plans))
    anchors = (
        rows.order_by(
            "child_id", "tutor_id", "quote__offer__subject_id", "-start", "-pk"
        )
        .distinct("child_id", "tutor_id", "quote__offer__subject_id")
        .values("pk")
    )
    rows = (
        rows.filter(pk__in=Subquery(anchors))
        .annotate(plan_id=Subquery(plans.values("pk")[:1]))
        .order_by("-start", "-pk")
    )
    batch = Paginator(rows, 12).get_page(int(page))
    entries = list(batch)
    records = StudyGoal.objects.in_bulk([b.plan_id for b in entries if b.plan_id])
    items = []
    for b in entries:
        goal = records.get(b.plan_id)
        if parent or (goal and goal.shared):
            items.append(summary(b, goal, parent))
    return dict(
        month=month,
        months=dates,
        editable=month in dates[:2],
        page=batch.number,
        pages=batch.paginator.num_pages,
        items=items,
    )


def report(b, plan, month):
    fields = open_box(plan.payload)
    stream = io.StringIO(newline="")
    writer = csv.writer(stream, delimiter=";", quoting=csv.QUOTE_ALL)
    writer.writerow(
        ["Mois", "Matière", "Objectif", "Chapitre", "Compétence", "Niveau", "Examen"]
    )
    values = [
        month,
        b.quote.offer.subject.title,
        *[fields[k] for k in ("objective", "chapter", "skill", "level", "exam")],
    ]

    def escape(value):
        value = display_public(value).strip()
        return "'" + value if value.startswith(("=", "-", "+", "@")) else value

    writer.writerow([escape(v) for v in values])
    return {"csv": "\ufeff" + stream.getvalue()}


def handle(r, p, id, s, d):
    parent = s.role == "parent"
    require(
        (parent or s.role == "teacher" and s.owner.approved)
        and not s.owner.fixture
        and s.sms_verified,
        "Compte vérifié requis.",
        403,
    )
    limit(f"study-goals:{s.owner_id}", 60, 60)
    dates = months()
    if not parent:
        dates = dates[:2]
    if p == ROOT:
        require(not d)
        return listing(s, r.query_params, parent, dates)
    require(
        not r.query_params and d.get("month") in dates and type(d.get("version")) is int
    )
    month = d["month"]
    start = period(month)[0].date()
    b = one(lessons(s).select_for_update(of=("self",)), pk=id)
    one(Child.objects.select_for_update(), pk=b.child_id, owner_id=b.quote.parent_id)
    key = scope(b.child_id, b.tutor_id, b.quote.offer.subject_id, start)
    plan = StudyGoal.objects.select_for_update().filter(**key).first()
    require(parent or (plan and plan.shared), "Partage indisponible.", 403)
    require(
        d["version"] == (plan.version if plan else 0),
        "Le bilan a changé. Actualisez.",
        409,
    )
    command = d.get("action")
    keys = {"version", "action", "month"}
    if command == "export":
        require(set(d) == keys)
        require(
            plan and plan.payload and (parent or plan.export_allowed),
            "Export non autorisé.",
            403,
        )
        audit(s.owner, "Export du bilan d’objectifs", plan)
        return report(b, plan, month)
    if command != "revoke":
        require(
            month in dates[:2]
            and b.tutor.active
            and b.tutor.approved
            and "teacher" in b.tutor.roles
            and not banned(b.tutor, b.quote.parent),
            "Suivi indisponible.",
            409,
        )
    if command == "share":
        require(parent, "Accord du parent requis.", 403)
        require(set(d) == keys | {"allowExport"} and type(d["allowExport"]) is bool)
        require(not plan or not plan.shared, "Partage déjà actif.", 409)
        plan = plan or StudyGoal(**key, version=0)
        plan.shared = True
        plan.export_allowed = d["allowExport"]
        label = "Partage des objectifs mensuels autorisé"
    elif command == "revoke":
        require(parent, "Accord du parent requis.", 403)
        require(set(d) == keys and plan and plan.shared, "Partage déjà fermé.", 409)
        plan.shared = False
        plan.export_allowed = False
        plan.extra = "none"
        label = "Partage des objectifs retiré"
    elif command == "update":
        require(not parent, "Répétiteur requis.", 403)
        require(set(d) == keys | FIELDS and d["exam"] in EXAMS and d["level"] in LEVELS)
        plan.payload = seal({k: clean_public(d[k], 140) for k in FIELDS})
        label = "Bilan des objectifs mis à jour"
    elif command in ("ask", "withdraw", "accept", "decline"):
        require(parent == (command in ("ask", "withdraw")), "Rôle interdit.", 403)
        require(
            set(d) == keys and plan and plan.shared and plan.payload,
            "Bilan requis.",
            409,
        )
        require(
            (command == "ask" and plan.extra == "none")
            or (command != "ask" and plan.extra == "pending"),
            "Demande déjà traitée.",
            409,
        )
        plan.extra = {
            "ask": "pending",
            "withdraw": "none",
            "accept": "accepted",
            "decline": "declined",
        }[command]
        label = {
            "ask": "Cours supplémentaire souhaité",
            "withdraw": "Demande de cours retirée",
            "accept": "Cours supplémentaire à planifier",
            "decline": "Cours supplémentaire indisponible",
        }[command]
    else:
        require(False, "Commande inconnue.")
    plan.version += 1
    plan.save()
    recipient = b.tutor if parent else b.quote.parent
    if command == "revoke" and (
        not recipient.active or banned(b.tutor, b.quote.parent)
    ):
        recipient = None
    audit(s.owner, label, plan, recipient)
    return dict(version=plan.version)
