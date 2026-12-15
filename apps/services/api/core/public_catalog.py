"""E152. Catalogue anonyme des matières, sans identité ni position des personnes."""

import re
from django.db.models import Count
from .common import clean, digest, limit, now, require
from .contact import source
from .models import Offer
from .public_text import has_contact
from .zones import centers


def listing(request):
    limit("public-catalog:" + digest(source(request)), 90, 60)
    params = request.query_params
    require(not request.data and set(params) <= {"area", "grade", "q", "page"})
    require(all(len(params.getlist(key)) == 1 for key in params))
    raw = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,4}", raw))
    page = int(raw)
    areas = sorted(key for key in centers(False) if not has_contact(key))
    if "area" in params:
        require(params["area"] in areas, "Secteur non reconnu.")
        areas_filter = [params["area"]]
    else:
        areas_filter = areas
    offers = Offer.objects.filter(
        active=True,
        area__in=areas_filter,
        subject__active=True,
        tutor__fixture=False,
        tutor__approved=True,
        tutor__active=True,
        tutor__roles__contains=["teacher"],
    )
    if "grade" in params:
        offers = offers.filter(grade=clean(params["grade"], 20))
    if "q" in params:
        offers = offers.filter(subject__title__icontains=clean(params["q"], 80))
    # Aucun prix individuel, emploi du temps, contact ni compte identifiable.
    subjects = (
        offers.values("subject__title")
        .annotate(total=Count("tutor_id", distinct=True))
        .order_by("subject__title")
    )
    start = (page - 1) * 20
    rows = list(subjects[start : start + 21])
    return dict(
        items=[
            dict(subject=row["subject__title"], multiple=row["total"] >= 3)
            for row in rows[:20]
            if not has_contact(row["subject__title"])
        ],
        page=page,
        more=len(rows) > 20,
        areas=areas if page == 1 else [],
        updated=now(),
    )


def public_tutor(request):
    """E153. Aucun identifiant de compte, prix, lieu, contact ni texte de la fiche."""
    from .tutor_link_models import TutorLink
    from .tutor_links import courses

    limit("public-tutor:" + digest(source(request)), 60, 60)
    params = request.query_params
    require(
        not request.data and set(params) == {"key"} and len(params.getlist("key")) == 1
    )
    key = params["key"]
    require(re.fullmatch("[a-zA-Z0-9_-]{43}", key))
    link = (
        TutorLink.objects.select_related("tutor")
        .filter(
            fingerprint=digest("tutor-link:" + key),
            tutor__active=True,
            tutor__fixture=False,
            tutor__approved=True,
            tutor__roles__contains=["teacher"],
            tutor__professionalprofile__published=True,
        )
        .first()
    )
    items = courses(link.tutor) if link else []
    require(items, "Fiche indisponible.", 404)
    return dict(items=items)
