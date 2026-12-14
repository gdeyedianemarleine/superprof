"""F10 / F12. Public catalog scoped to one authorized search, draft preview."""

from uuid import UUID
from django.db import transaction

from .common import clean, date, limit, mins, now, one, require
from .models import Offer, Subject
from .public_text import clean_public, has_contact

ROUTES = {"searches/<uuid:id>/profile": "GET", "me/offers/preview": "POST"}
AREAS = ("Cocody", "Angré")
BADGES = (
    dict(
        label="Identité vérifiée",
        scope="Un vérificateur a contrôlé la pièce d’identité présentée dans ce dossier.",
    ),
    dict(
        label="Diplôme vérifié",
        scope="Le diplôme présenté a été contrôlé. Ce contrôle ne garantit ni le comportement ni les résultats scolaires.",
    ),
)


def public_name(value):
    parts = value.split()
    if not parts or not parts[0][0].isalpha() or has_contact(value):
        return "Répétiteur"
    first = parts[0]
    if not all(c.isalpha() or c in "-’'." for c in first):
        return "Répétiteur"
    return (
        f"{first} {parts[1][0].upper()}."
        if len(parts) > 1 and parts[1][0].isalpha()
        else first
    )


def details(offer):
    from .geo import cost

    durations = sorted(offer.durations)
    return dict(
        subject=offer.subject.title,
        grade=offer.grade,
        area=offer.area,
        hourly=offer.hourly,
        travel=offer.travel,
        durations=durations,
        prices=[dict(duration=n, total=cost(offer, n)["total"]) for n in durations],
    )


def validated_offer(owner, data, *, write):
    fields = {"subject", "grade", "area", "hourly", "travel", "durations", "radius"}
    require(
        fields <= set(data) <= fields | {"active", "version"},
        "Vérifiez les champs de l’offre.",
    )
    area = clean(data["area"])
    require(area in AREAS, "Secteur indisponible. Choisissez Cocody ou Angré.")
    grade = clean_public(data["grade"], 20)
    durations = data["durations"]
    version = data.get("version", 1)
    active = data.get("active", True)
    require(type(active) is bool and type(version) is int and version >= 1)
    require(
        all(type(data[k]) is int for k in ("radius", "hourly", "travel"))
        and data["radius"] in (2000, 5000, 10000)
        and 0 < data["hourly"] <= 1000000
        and 0 <= data["travel"] <= 100000,
        "Vérifiez le tarif, le déplacement et le rayon (2, 5 ou 10 km).",
    )
    require(
        isinstance(durations, list)
        and 1 <= len(durations) <= 3
        and all(type(n) is int and n in (60, 90, 120) for n in durations)
        and len(set(durations)) == len(durations),
        "Proposez 60, 90 ou 120 minutes sans doublon.",
    )
    subjects = Subject.objects.select_for_update() if write else Subject.objects
    subject = one(subjects, title=clean(data["subject"]), active=True)
    key = dict(tutor=owner, subject=subject, grade=grade, area=area)
    records = Offer.objects.filter(**key).order_by("-active", "-created")
    if write:
        records = records.select_for_update()
    offer = records.first() or Offer(**key)
    require(offer.version == version, "Offre modifiée. Actualisez les tarifs.", 409)
    offer.active = active
    offer.hourly = data["hourly"]
    offer.travel = data["travel"]
    offer.radius = data["radius"]
    offer.durations = sorted(durations)
    return offer


@transaction.atomic
def save_offer(owner, data):
    offer = validated_offer(owner, data, write=True)
    offer.version += 1
    offer.save()
    return {"id": offer.pk}


def handle(r, route, identifier, s, data):
    if route == "me/offers/preview":
        require(s.role == "teacher", "Rôle interdit.", 403)
        offer = validated_offer(s.owner, data, write=False)
        return dict(**details(offer), radius=offer.radius, published=False)

    from .geo import candidates

    require(s.role == "parent", "Rôle interdit.", 403)
    require(
        set(r.query_params) == {"offer"} and len(r.query_params.getlist("offer")) == 1,
        "Choisissez une seule offre.",
    )
    offer_id = str(UUID(r.query_params["offer"]))
    limit("profile:" + str(s.owner_id), 60, 600)
    search = one(
        s.search_set.select_related("home"), pk=identifier, home__owner=s.owner
    )
    t = now()
    require(search.expires > t and not search.home.archived, "Recherche expirée.", 410)
    start = (
        date(search.filters["start"]) if search.filters.get("start") else t + mins(45)
    )
    # Respect the same privacy boundary as the results and the slots endpoint.
    ranked = candidates(s.owner, search.home, search.filters, start, t, page_size=20)
    selected = next((row for row in ranked if row["id"] == offer_id), None)
    require(selected is not None, "Offre indisponible.", 404)
    catalog = (
        Offer.objects.filter(
            tutor_id=selected["tutor"],
            tutor__approved=True,
            tutor__active=True,
            tutor__roles__contains=["teacher"],
            active=True,
            subject__active=True,
            area__in=AREAS,
        )
        .select_related("subject", "tutor")
        .defer("tutor__phone", "tutor__calendar", "tutor__reason")
        .order_by("subject__title", "grade", "area", "pk")
    )
    offers = [
        dict(id=str(o.pk), **details(o)) for o in catalog if not has_contact(o.grade)
    ]
    require(any(o["id"] == offer_id for o in offers), "Offre indisponible.", 404)
    badges = (
        [
            dict(
                label=b["label"],
                scope="Vérification simulée dans la démo. " + b["scope"],
            )
            for b in BADGES
        ]
        if catalog[0].tutor.fixture
        else list(BADGES)
    )
    return dict(
        offer=offer_id,
        tutor=selected["tutor"],
        name=selected["name"],
        bio=selected["bio"],
        language=selected["language"],
        badges=badges,
        offers=offers,
    )
