"""Fiche professionnelle volontaire, accessible uniquement dans le catalogue autorisé."""

from .common import audit, limit, one, open_box, require, seal
from .models import Account, Booking, Offer
from .professional_models import ProfessionalProfile
from .public_text import WARNING, clean_public, has_contact

ROUTES = {"me/professional": "GET PUT"}
LENGTHS = dict(
    title=80,
    presentation=500,
    degree=120,
    certifications=180,
    methods=400,
    streams=100,
    languages=100,
    career=400,
)


def safe(fields):
    combined = " ".join(fields[k] for k in LENGTHS)
    return (
        not has_contact(combined)
        and "@" not in combined
        and sum(c.isdigit() for c in combined) < 9
    )


def validate(fields, publishing):
    require(isinstance(fields, dict) and fields.keys() == LENGTHS.keys() | {"years"})
    years = fields["years"]
    require(years is None or type(years) is int and 0 <= years <= 80)
    values = {
        k: clean_public(fields[k], maximum) if fields[k] != "" else ""
        for k, maximum in LENGTHS.items()
    }
    require(
        safe(values) and all(not v or v.isprintable() for v in values.values()), WARNING
    )
    require(
        not publishing or all(values[k] for k in ("title", "presentation", "methods")),
        "Pour publier, indiquez le titre, la présentation et les méthodes.",
    )
    return dict(values, years=years)


def published_fields(encrypted):
    # The catalog selects published fields for active, approved tutors only.
    stored = open_box(encrypted)
    if safe(stored):
        return {k: stored[k] for k in (*LENGTHS, "years")}
    return None


def handle(r, p, id, s, d):
    require(s.role == "teacher", "Espace répétiteur uniquement.", 403)
    require(not r.query_params)
    owner = s.owner
    write = r.method == "PUT"
    if write:
        limit("professional:" + str(owner.pk), 30, 600)
        owner = one(
            Account.objects.select_for_update(),
            pk=owner.pk,
            active=True,
            roles__contains=["teacher"],
        )
    profile = ProfessionalProfile.objects.filter(
        tutor=owner
    ).first() or ProfessionalProfile(tutor=owner)
    if write:
        require(
            set(d) == {"fields", "version", "published"}
            and type(d["published"]) is bool
            and type(d["version"]) is int
        )
        require(
            d["version"] == profile.version,
            "Fiche modifiée ailleurs. Actualisez avant de continuer.",
            409,
        )
        require(
            not d["published"] or owner.approved,
            "Faites valider votre candidature avant publication.",
            403,
        )
        fields = validate(d["fields"], d["published"])
        profile.encrypted = seal(fields)
        profile.published = d["published"]
        profile.version += 1
        profile.save()
        if not profile.published:
            from .tutor_links import revoke

            revoke(owner)
        audit(
            owner,
            (
                "Publication du profil professionnel"
                if profile.published
                else "Profil professionnel privé"
            ),
            profile,
        )
    else:
        require(not d)
        fields = (
            open_box(profile.encrypted)
            if profile.version
            else dict.fromkeys(LENGTHS, "") | {"years": None}
        )
    return dict(
        fields=fields,
        version=profile.version,
        approved=owner.approved,
        published=profile.published and owner.approved,
        completion=round(
            100
            * sum(value not in ("", None) for value in fields.values())
            / len(fields)
        ),
        stats=dict(
            lessons=Booking.objects.filter(tutor=owner, state="Terminée").count(),
            offers=Offer.objects.filter(
                tutor=owner, active=True, subject__active=True
            ).count(),
        ),
    )
