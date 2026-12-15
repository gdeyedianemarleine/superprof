"""Emploi et formation. Aucun partage automatique de CV avec une école."""

from datetime import date as day
from django.conf import settings
from django.core.paginator import Paginator
from django.db.models import Q
from django.utils.timezone import localdate

from .common import audit, date, now, one, open_box, require, seal
from .public_text import clean_public
from .recruitment_models import (
    CareerPost,
    CareerApplication,
    CareerFavorite,
    CareerSubscription,
)

ROUTES = {
    "careers": "GET POST",
    "careers/subscription": "POST",
    "careers/<uuid:id>": "POST",
    "career-applications": "GET",
    "career-applications/<uuid:id>": "POST",
}
KINDS = ("job", "course", "webinar")


def post_data(o):
    return dict(
        id=o.pk,
        kind=o.kind,
        title=o.title,
        school=o.school,
        area=o.area,
        subject=o.subject,
        qualification=o.qualification,
        description=o.description,
        deadline=o.deadline,
        state=o.state,
        steps=len(o.chapters),
    )


def application_data(a, admin):
    row = dict(
        id=a.pk,
        post=post_data(a.post),
        diploma=a.diploma,
        years=a.years,
        state=a.state,
        interview=a.interview,
        progress=a.progress,
        version=a.version,
        certified=a.certified,
    )
    if admin:
        row["candidate"] = a.pk.hex[:8]
    else:
        row["chapters"] = a.post.chapters
    return row


def listing(params, actor, admin, applications):
    allowed = {"page", "subject", "area", "qualification", "kind", "q"}
    allowed |= (
        {"diploma", "years"}
        if applications
        else ({"state"} if admin else {"favorites"})
    )
    require(set(params) <= allowed and all(len(params.getlist(k)) == 1 for k in params))
    page = params.get("page", "1")
    require(page.isascii() and page.isdigit() and 0 < len(page) <= 7 and int(page) > 0)
    posts = CareerPost.objects.filter(fixture=actor.fixture)
    if not admin and not applications:
        posts = posts.filter(state="published", deadline__gte=localdate())
    if params.get("state"):
        require(params["state"] in ("draft", "published", "archived"))
        posts = posts.filter(state=params["state"])
    if params.get("kind"):
        require(params["kind"] in KINDS)
        posts = posts.filter(kind=params["kind"])
    for k in ("subject", "area", "qualification"):
        if params.get(k):
            posts = posts.filter(**{k + "__icontains": clean_public(params[k])})
    query = clean_public(params["q"]) if params.get("q") else ""
    if applications:
        rows = CareerApplication.objects.select_related("post").filter(
            post__in=posts, tutor__fixture=actor.fixture
        )
        if not admin:
            rows = rows.filter(tutor=actor)
        if params.get("years"):
            n = params["years"]
            require(n.isascii() and n.isdigit() and len(n) <= 2 and int(n) <= 80)
            rows = rows.filter(years__gte=int(n))
        if params.get("diploma"):
            rows = rows.filter(diploma__icontains=clean_public(params["diploma"]))
        if query:
            rows = rows.filter(
                Q(post__title__icontains=query)
                | Q(post__school__icontains=query)
                | Q(diploma__icontains=query)
                | Q(pk__istartswith=query)
            )
    else:
        if query:
            posts = posts.filter(Q(title__icontains=query) | Q(school__icontains=query))
        if "favorites" in params:
            require(params["favorites"] == "1")
            posts = posts.filter(careerfavorite__tutor=actor)
        rows = posts
    section = Paginator(rows.order_by("-created", "-id"), 15).get_page(int(page))
    items = list(section)
    if applications:
        data = [application_data(a, admin) for a in items]
    elif admin:
        data = [post_data(o) | {"chapters": o.chapters} for o in items]
    else:
        favorites = set(
            CareerFavorite.objects.filter(tutor=actor, post__in=items).values_list(
                "post_id", flat=True
            )
        )
        applied = set(
            CareerApplication.objects.filter(tutor=actor, post__in=items).values_list(
                "post_id", flat=True
            )
        )
        data = [
            post_data(o) | {"favorite": o.pk in favorites, "applied": o.pk in applied}
            for o in items
        ]
    return dict(
        items=data,
        page=section.number,
        pages=section.paginator.num_pages,
        total=section.paginator.count,
        updated=now(),
        subscribed=not admin
        and CareerSubscription.objects.filter(tutor=actor).exists(),
    )


def create(actor, d):
    require(
        set(d)
        == {
            "kind",
            "title",
            "school",
            "area",
            "subject",
            "qualification",
            "description",
            "deadline",
            "chapters",
        }
    )
    require(d["kind"] in KINDS and isinstance(d["deadline"], str))
    deadline = day.fromisoformat(d["deadline"])
    require(deadline >= localdate(), "Date limite dépassée.")
    units = d["chapters"]
    require(
        isinstance(units, list)
        and len(units) <= 30
        and bool(units) == (d["kind"] == "course"),
        "Indiquez une à trente étapes uniquement pour les formations.",
    )
    obj = CareerPost.objects.create(
        fixture=actor.fixture,
        kind=d["kind"],
        title=clean_public(d["title"], 120),
        description=clean_public(d["description"], 2500),
        deadline=deadline,
        chapters=[clean_public(u, 2000) for u in units],
        **{
            k: clean_public(d[k])
            for k in ("area", "school", "subject", "qualification")
        }
    )
    audit(actor, "Brouillon de recrutement", obj)
    return post_data(obj)


def decision(actor, obj, d, admin):
    action = d.get("action")
    if action == "cv":
        require(admin, "Administration requise.", 403)
        require(set(d) == {"action"} and obj.cv)
        audit(actor, "Consultation CV", obj)
        return {"cv": open_box(obj.cv)}
    require(admin == (action != "advance"), "Décision interdite.", 403)
    require(
        set(d)
        == (
            {"action", "version", "interview"}
            if action == "interview"
            else {"action", "version"}
        )
    )
    require(
        type(d["version"]) is int and d["version"] == obj.version,
        "Actualisez ce dossier.",
        409,
    )
    if action == "advance":
        require(obj.state == "enrolled" and obj.progress < len(obj.post.chapters))
        obj.progress += 1
        if obj.progress == len(obj.post.chapters):
            obj.state = "completed"
    elif action == "certify":
        require(obj.state == "completed")
        obj.state = "certified"
        obj.certified = now()
    else:
        require(obj.post.kind == "job" and obj.state in ("pending", "interview"))
        require(action in ("accepted", "declined", "interview"))
        if action == "interview":
            stamp = date(d["interview"])
            require(stamp > now(), "Choisissez une date future.")
            obj.interview = stamp
        else:
            obj.interview = None
        obj.state = action
    obj.version += 1
    obj.save()
    audit(actor, "Mise à jour emploi ou formation", obj, obj.tutor if admin else None)
    return application_data(obj, admin)


def handle(r, p, id, s, d):
    actor = s.owner
    admin = s.role == "admin"
    require(
        (admin and actor.roles == ["admin"] and (s.sms_verified or settings.TESTING))
        or s.role == "teacher",
        "Espace réservé.",
        403,
    )
    if r.method == "GET":
        return listing(r.query_params, actor, admin, p == "career-applications")
    if p == "careers":
        require(admin, "Administration requise.", 403)
        return create(actor, d)
    if p == "careers/subscription":
        require(not admin, "Réservé au répétiteur.", 403)
        require(set(d) == {"enabled"} and type(d["enabled"]) is bool)
        if d["enabled"]:
            CareerSubscription.objects.get_or_create(tutor=actor)
        else:
            CareerSubscription.objects.filter(tutor=actor).delete()
        audit(actor, "Préférences emploi et formation", actor)
        return dict(subscribed=d["enabled"])
    if p.startswith("career-applications/"):
        rows = (
            CareerApplication.objects.select_for_update(of=("self",))
            .select_related("post")
            .filter(post__fixture=actor.fixture, tutor__fixture=actor.fixture)
        )
        return decision(
            actor, one(rows if admin else rows.filter(tutor=actor), pk=id), d, admin
        )
    posts = CareerPost.objects.select_for_update().filter(fixture=actor.fixture)
    action = d.get("action")
    if admin:
        obj = one(posts, pk=id)
        require(set(d) == {"action"} and action in ("publish", "archive"))
        if action == "publish":
            require(
                obj.state == "draft" and obj.deadline >= localdate(),
                "Annonce expirée ou publiée.",
                409,
            )
            obj.state = "published"
            subs = CareerSubscription.objects.filter(
                tutor__fixture=actor.fixture,
                tutor__active=True,
                tutor__roles__contains=["teacher"],
            )
            for sub in subs.select_related("tutor").iterator(chunk_size=100):
                audit(actor, "Nouvelle offre emploi ou formation", obj, sub.tutor)
        else:
            require(obj.state != "archived", "Annonce archivée.", 409)
            obj.state = "archived"
        obj.save(update_fields=["state"])
        audit(
            actor,
            "Publication offre" if action == "publish" else "Archivage offre",
            obj,
        )
        return post_data(obj)
    obj = one(posts, pk=id, state="published", deadline__gte=localdate())
    if action == "favorite":
        require(set(d) == {"action", "enabled"} and type(d["enabled"]) is bool)
        if d["enabled"]:
            CareerFavorite.objects.get_or_create(tutor=actor, post=obj)
        else:
            CareerFavorite.objects.filter(tutor=actor, post=obj).delete()
        return {"favorite": d["enabled"]}
    require(action == "apply")
    args = {"state": "enrolled"}
    if obj.kind == "job":
        require(actor.approved, "Faites valider votre profil avant de postuler.", 403)
        require(set(d) == {"action", "diploma", "years", "cv"})
        require(type(d["years"]) is int and 0 <= d["years"] <= 80)
        args = dict(
            diploma=clean_public(d["diploma"]),
            years=d["years"],
            cv=seal(clean_public(d["cv"], 3000)),
        )
    else:
        require(set(d) == {"action"})
    entry, created = CareerApplication.objects.get_or_create(
        post=obj, tutor=actor, defaults=args
    )
    if created:
        audit(actor, "Candidature ou inscription", entry)
    return application_data(entry, False)
