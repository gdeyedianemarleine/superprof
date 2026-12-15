"""Devoirs de séance. Les deux participants autorisés peuvent suivre une remise."""

from datetime import date, timedelta
import re

from django.core.paginator import Paginator
from django.db.models import F, OuterRef, Subquery
from django.utils import timezone

from .common import audit, limit, now, one, open_box, require, seal
from .models import Block, Booking, HomeworkRevision
from .public_text import clean_public, display_public

ROOT = "me/homework"
ROUTES = {ROOT: "GET", ROOT + "/<uuid:id>": "POST"}


def permitted(s):
    parent = s.role == "parent"
    other = "tutor_id" if parent else "quote__parent_id"
    owned = "quote__parent_id" if parent else "tutor_id"
    lessons = Booking.objects.filter(
        state="Terminée",
        child__owner_id=F("quote__parent_id"),
        tutor__fixture=s.owner.fixture,
        quote__parent__fixture=s.owner.fixture,
        tutor__active=True,
        quote__parent__active=True,
        **{owned: s.owner_id},
    ).select_related("child", "quote")
    for forbidden in (
        Block.objects.filter(owner=s.owner).values("target_id"),
        Block.objects.filter(target=s.owner).values("owner_id"),
    ):
        lessons = lessons.exclude(**{other + "__in": forbidden})
    return lessons


def list_work(q, lessons, parent, today):
    require(set(q) <= {"filter", "page"} and all(len(q.getlist(k)) == 1 for k in q))
    page = q.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,5}", page))
    state = q.get("filter", "all")
    require(state in ("all", "available", "pending", "late", "done", "corrected"))
    latest = HomeworkRevision.objects.filter(booking=OuterRef("pk")).order_by(
        "-version"
    )
    lessons = lessons.annotate(
        revision=Subquery(latest.values("pk")[:1]),
        work=Subquery(latest.values("state")[:1]),
        due=Subquery(latest.values("due")[:1]),
    )
    if parent:
        lessons = lessons.filter(work__isnull=False)
    if state == "available":
        require(not parent, "Accès réservé au répétiteur.", 403)
        lessons = lessons.filter(work__isnull=True)
    elif state == "late":
        lessons = lessons.filter(work="pending", due__lt=today)
    elif state != "all":
        lessons = lessons.filter(work=state)
    batch = Paginator(lessons.order_by("-start", "id"), 12).get_page(int(page))
    rows = list(batch)
    records = HomeworkRevision.objects.in_bulk([b.revision for b in rows if b.revision])
    items = []
    for b in rows:
        work = records.get(b.revision)
        items.append(
            dict(
                id=b.pk,
                subject=display_public(b.quote.filters["subject"]),
                learner=display_public(b.child.nickname),
                start=b.start,
                version=work.version if work else 0,
                state=b.work or "available",
                due=b.due,
                late=b.work == "pending" and b.due < today,
                **(
                    open_box(work.payload)
                    if work
                    else {"exercise": display_public(b.exercise)}
                ),
            )
        )
    return dict(
        items=items,
        page=batch.number,
        pages=batch.paginator.num_pages,
        updated=now(),
        today=today,
    )


def handle(r, p, id, s, d):
    require(s.role in ("parent", "teacher"), "Accès refusé.", 403)
    parent = s.role == "parent"
    today = timezone.localdate()
    lessons = permitted(s)
    if p == ROOT:
        require(not d)
        return list_work(r.query_params, lessons, parent, today)
    require(not r.query_params)
    action = d.get("action")
    require(action in ("assign", "done", "correct"))
    require((action == "done") == parent, "Action interdite.", 403)
    require(
        set(d)
        == {"version", "action", "text"} | ({"due"} if action == "assign" else set())
    )
    limit("homework:" + str(s.owner_id), 80, 600)
    b = one(lessons.select_for_update(of=("self",)), pk=id)
    previous = HomeworkRevision.objects.filter(booking=b).order_by("-version").first()
    version = previous.version if previous else 0
    require(
        type(d["version"]) is int and d["version"] == version,
        "Devoir modifié. Actualisez.",
        409,
    )
    state = previous.state if previous else "available"
    content = open_box(previous.payload) if previous else {}
    if action == "assign":
        require(state in ("available", "pending"), "Ce travail est déjà remis.", 409)
        require(
            isinstance(d["due"], str)
            and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", d["due"])
        )
        due = date.fromisoformat(d["due"])
        require(
            today <= due <= today + timedelta(days=365),
            "Choisissez une échéance dans les 365 prochains jours.",
        )
        content["exercise"] = clean_public(d["text"], 1200)
        state = "pending"
        label = "Devoir à réaliser"
    elif action == "done":
        require(state == "pending", "Aucun devoir à remettre.", 409)
        due = previous.due
        content.update(
            answer=clean_public(d["text"], 1200) if d["text"] != "" else "",
            submitted=today.isoformat(),
            submittedLate=today > due,
        )
        state = "done"
        label = "Devoir remis"
    else:
        require(state == "done", "Attendez la remise du devoir.", 409)
        due = previous.due
        content["feedback"] = clean_public(d["text"], 1200)
        state = "corrected"
        label = "Devoir corrigé"
    item = HomeworkRevision.objects.create(
        booking=b, version=version + 1, due=due, state=state, payload=seal(content)
    )
    audit(s.owner, label, item, b.tutor if parent else b.quote.parent)
    return dict(version=item.version)
