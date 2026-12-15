"""F10 / F12. Public catalog scoped to one authorized search, draft preview."""

from uuid import UUID
from django.db import transaction

from .common import clean, date, limit, mins, now, one, require
from .models import Block, Offer, Subject
from .public_text import clean_public, display_public, has_contact

ROUTES = {"searches/<uuid:id>/profile": "GET", "me/offers/preview": "POST"}
from django.conf import settings

from .models import ServiceZone
from django.db.models import Q, Case, When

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
    require(
        area in settings.CITY.centers
        or ServiceZone.objects.filter(
            fixture=owner.fixture, active=True, label=area
        ).exists(),
        "Secteur indisponible dans cette ville.",
    )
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
    from . import price_history

    offer = validated_offer(owner, data, write=True)
    before = price_history.previous(offer)
    offer.version += 1
    offer.save()
    price_history.record(offer, before)
    return {"id": offer.pk}


def handle(r, route, identifier, s, data):
    if route == "me/offers/preview":
        require(s.role == "teacher", "Rôle interdit.", 403)
        offer = validated_offer(s.owner, data, write=False)
        return dict(**details(offer), radius=offer.radius, published=False)

    require(s.role == "parent", "Rôle interdit.", 403)
    require(
        set(r.query_params) == {"offer"} and len(r.query_params.getlist("offer")) == 1,
        "Choisissez une seule offre.",
    )
    return searched_profile(s, identifier, str(UUID(r.query_params["offer"])))


def searched_profile(s, identifier, offer_id):
    """Apply the same session, expiry and visibility checks before saving."""
    from .geo import candidates, visible_offer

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
    selected = visible_offer(ranked, offer_id)
    require(selected is not None, "Offre indisponible.", 404)
    profile = public_catalog(s.owner, [selected["tutor"]]).get(selected["tutor"])
    require(
        profile and any(o["id"] == offer_id for o in profile["offers"]),
        "Offre indisponible.",
        404,
    )
    if not s.owner.fixture:
        from .profile_facts import activity_rates

        rates = activity_rates(selected["tutor"], t)
        if rates:
            profile["activityRates"] = rates
    return dict(offer=offer_id, **profile)


def public_catalog(parent, tutor_ids):
    """Current public data only. No session, schedule, location or presence join."""
    from .professional import published_fields

    catalog = (
        Offer.objects.filter(
            tutor_id__in=tutor_ids,
            tutor__approved=True,
            tutor__active=True,
            tutor__fixture=parent.fixture,
            tutor__roles__contains=["teacher"],
            active=True,
            subject__active=True,
        )
        .filter(
            Q(area__in=list(settings.CITY.centers))
            | Q(
                area__in=ServiceZone.objects.filter(
                    fixture=parent.fixture, active=True
                ).values("label")
            )
        )
        .exclude(tutor=parent)
        .exclude(tutor_id__in=Block.objects.filter(owner=parent).values("target_id"))
        .exclude(tutor_id__in=Block.objects.filter(target=parent).values("owner_id"))
        .annotate(
            public_profile=Case(
                When(
                    tutor__professionalprofile__published=True,
                    then="tutor__professionalprofile__encrypted",
                )
            )
        )
        .select_related("subject", "tutor")
        .only(
            "id",
            "version",
            "subject__title",
            "grade",
            "area",
            "hourly",
            "travel",
            "durations",
            "tutor__name",
            "tutor__bio",
            "tutor__language",
            "tutor__fixture",
        )
        .order_by("subject__title", "grade", "area", "pk")
    )
    profiles = {}
    for offer in catalog:
        if has_contact(offer.grade) or has_contact(offer.subject.title):
            continue
        key = str(offer.tutor_id)
        if key not in profiles:
            tutor = offer.tutor
            prefix = "Vérification simulée dans la démo. " if tutor.fixture else ""
            profiles[key] = dict(
                tutor=key,
                name=public_name(tutor.name),
                bio=display_public(tutor.bio),
                language=display_public(tutor.language),
                badges=[
                    dict(label=b["label"], scope=prefix + b["scope"]) for b in BADGES
                ],
                offers=[],
            )
            if offer.public_profile:
                fields = published_fields(offer.public_profile)
                if fields:
                    profiles[key]["professional"] = fields
        profiles[key]["offers"].append(dict(id=str(offer.pk), **details(offer)))
    return profiles
