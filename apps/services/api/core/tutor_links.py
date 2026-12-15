"""R032. Un lien révocable expose seulement les matières et classes actives."""

from secrets import token_urlsafe

from django.db import transaction

from .common import audit, digest, limit, one, open_box, require, seal
from .models import Account, Offer, ProfessionalProfile
from .public_text import has_contact
from .tutor_link_models import TutorLink

ROUTES = {"me/tutor-link": "GET POST"}
GRADES = {
    "CP1",
    "CP2",
    "CE1",
    "CE2",
    "CM1",
    "CM2",
    "6e",
    "5e",
    "4e",
    "3e",
    "2nde",
    "1re",
    "Terminale",
    "BTS 1",
    "BTS 2",
    "Licence 1",
    "Licence 2",
    "Licence 3",
    "Master 1",
    "Master 2",
}


def courses(tutor):
    rows = (
        Offer.objects.filter(
            tutor=tutor,
            active=True,
            grade__in=GRADES,
            subject__active=True,
        )
        .order_by("subject__title", "grade")
        .values_list("subject__title", "grade")
        .distinct()
    )
    return [
        dict(subject=subject, grade=grade)
        for subject, grade in rows
        if not has_contact(subject) and "@" not in subject and subject.isprintable()
    ]


def revoke(owner):
    # L'appelant a verrouillé le compte du répétiteur.
    link = TutorLink.objects.filter(tutor=owner, fingerprint__isnull=False).first()
    if link:
        link.encrypted = ""
        link.fingerprint = None
        link.version += 1
        link.save()
        audit(owner, "Révocation du lien public", owner)
    return link


@transaction.atomic
def handle(r, p, id, s, d):
    require(
        s.role == "teacher" and s.sms_verified and not s.owner.fixture,
        "Compte répétiteur vérifié requis.",
        403,
    )
    require(not r.query_params)
    write = r.method == "POST"
    owner = s.owner
    if write:
        limit("tutor-link:" + str(owner.pk), 30, 600)
        owner = one(
            Account.objects.select_for_update(),
            pk=owner.pk,
            active=True,
            roles__contains=["teacher"],
            fixture=False,
        )
    else:
        require(not d)
    link = TutorLink.objects.filter(tutor=owner).first() or TutorLink(tutor=owner)
    allowed = (
        owner.approved
        and ProfessionalProfile.objects.filter(tutor=owner, published=True).exists()
    )
    items = courses(owner) if allowed else []
    if write:
        require(
            set(d) == {"version", "publish"}
            and type(d["version"]) is int
            and type(d["publish"]) is bool
        )
        require(d["version"] == link.version, "Lien modifié. Actualisez.", 409)
        if d["publish"]:
            require(
                items,
                "Publiez la fiche et une offre avec un niveau scolaire reconnu.",
                409,
            )
            key = token_urlsafe(32)
            link.fingerprint = digest("tutor-link:" + key)
            link.encrypted = seal(key)
            link.version += 1
            link.save()
            audit(
                owner, "Consentement au partage public des matières et niveaux", owner
            )
        else:
            link = revoke(owner)
            require(link, "Lien déjà retiré.", 409)
    return dict(
        version=link.version,
        active=bool(link.fingerprint),
        key=open_box(link.encrypted) if items and link.fingerprint else "",
        items=items,
    )
