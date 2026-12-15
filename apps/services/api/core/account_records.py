"""Fiches administratives pseudonymisées, réservées à l’administration Web."""

import re
from uuid import UUID

from django.conf import settings
from django.db.models import Count, F, Q

from .common import audit, limit, now, one, require
from .coverage import THRESHOLD
from .models import (
    Account,
    Booking,
    Child,
    Document,
    Event,
    Offer,
    ServiceZone,
    Session,
    VerifiedEmail,
)
from .public_text import display_public, has_contact
from .reservations_admin import STATES
from .schedule import normalize

ROOT = "admin/account-records"
OPEN = ROOT + "/<uuid:id>/open"
ROUTES = {ROOT: "GET", OPEN: "POST"}
ROLES = ("parent", "teacher")
SECTIONS = {
    "profile": "Synthèse",
    "services": "Prestations",
    "changes": "Modifications",
}
REASONS = {"support": "Assistance", "audit": "Contrôle interne", "dispute": "Litige"}
COMMON = {
    "Compte suspendu": "Compte suspendu",
    "Compte réactivé": "Compte réactivé",
    "Adresse e-mail vérifiée": "Adresse e-mail vérifiée",
    "Adresse e-mail retirée": "Adresse e-mail retirée",
    "Sessions révoquées": "Sessions révoquées",
}
TEACHER = {
    "Validation": "Candidature validée",
    "Révocation": "Validation retirée",
    "Refus du dossier": "Candidature refusée",
    "Dossier transmis": "Candidature transmise",
    "Présentation contrôlée": "Présentation contrôlée",
    "Agenda mis à jour": "Disponibilités modifiées",
}
PAGE = 15
DIPLOMA = ("missing", "submitted", "verified")


def accounts(role):
    require(role in ROLES)
    return Account.objects.filter(
        roles__contains=[role], roles__contained_by=list(ROLES), fixture=False
    )


def page_of(rows, page):
    total = rows.count()
    pages = max(1, (total + PAGE - 1) // PAGE)
    page = min(page, pages)
    return (
        dict(page=page, pages=pages, total=total),
        rows[(page - 1) * PAGE : page * PAGE],
    )


def listing(params):
    require(
        set(params) <= {"role", "q", "page"}
        and all(len(params.getlist(key)) == 1 for key in params)
    )
    role = params.get("role", "teacher")
    query = accounts(role)
    raw_page = params.get("page", "1")
    require(re.fullmatch(r"[1-9][0-9]{0,7}", raw_page))
    if "q" in params:
        prefix = params["q"].lower()
        if len(prefix) == 36 and str(UUID(prefix)) == prefix:
            prefix = UUID(prefix).hex
        require(re.fullmatch("[a-f0-9]{4,32}", prefix), "Référence de compte invalide.")
        query = query.filter(
            pk__range=(UUID(prefix.ljust(32, "0")), UUID(prefix.ljust(32, "f")))
        )
    meta, rows = page_of(query.order_by("-created", "pk"), int(raw_page))
    return dict(**meta, items=list(rows.values("id", "active", "created")))


def service_communes(offers):
    # Secteurs déclarés dans les offres, jamais les adresses ni les positions.
    # Plusieurs matières du même répétiteur ne changent pas le seuil.
    eligible = (
        Offer.objects.filter(
            area__in=offers.values("area"),
            active=True,
            subject__active=True,
            tutor__active=True,
            tutor__approved=True,
            tutor__fixture=False,
            tutor__roles__contains=["teacher"],
            tutor__roles__contained_by=list(ROLES),
        )
        .values("area")
        .annotate(teachers=Count("tutor_id", distinct=True))
        .filter(teachers__gte=THRESHOLD)
        .values_list("area", flat=True)
    )
    areas = set(eligible)
    names = set(
        ServiceZone.objects.filter(
            fixture=False, active=True, label__in=areas
        ).values_list("locality", flat=True)
    )
    names.update(settings.CITY.communes.get(area, "") for area in areas)
    return sorted(n for n in names if n and n.isprintable() and not has_contact(n))


def teacher_profile(owner, offers):
    # Seule la dernière pièce est pertinente, sans charger les fichiers.
    diploma = (
        Document.objects.filter(owner=owner, kind="Diplôme")
        .order_by("-created", "-pk")
        .values_list("pk", flat=True)
        .first()
    )
    status = "missing"
    if diploma:
        checked = owner.approved and Event.objects.filter(
            resource=diploma,
            action="Justificatif validé",
            actor__fixture=False,
        ).exists()
        status = "verified" if checked else "submitted"
    week = normalize(
        {key: owner.calendar[key] for key in "0123456" if key in owner.calendar}
    )
    return dict(
        diploma=status,
        weeklyDays=sum(bool(periods) for periods in week.values()),
        weeklyMinutes=sum(
            end - start for periods in week.values() for start, end in periods
        ),
        communes=service_communes(offers),
        minimumTeachers=THRESHOLD,
    )


def summary(owner, role, bookings, page):
    stats = bookings.aggregate(
        bookings=Count("pk"), completed=Count("pk", filter=Q(state="Terminée"))
    )
    validation = ""
    offers = Offer.objects.none()
    children = 0
    if role == "teacher":
        if owner.approved:
            validation = "Validée"
        elif owner.reason in ("En vérification", "Nouvelle pièce en vérification"):
            validation = "En vérification"
        else:
            validation = "Non validée"
        offers = Offer.objects.filter(tutor=owner, active=True, subject__active=True)
        extra = teacher_profile(owner, offers)
    else:
        children = Child.objects.filter(owner=owner).count()
        extra = dict(
            smsVerified=owner.active and Session.objects.filter(
                owner=owner, role="parent", sms_verified=True, expires__gt=now()
            ).exists()
        )
    meta, rows = page_of(offers.order_by("subject__title", "grade", "pk"), page)
    return dict(
        **meta,
        **stats,
        **extra,
        validation=validation,
        children=children,
        emailVerified=VerifiedEmail.objects.filter(owner=owner).exists(),
        offers=[
            dict(
                subject=display_public(subject),
                grade=display_public(grade),
                hourly=hourly,
            )
            for subject, grade, hourly in rows.values_list(
                "subject__title", "grade", "hourly"
            )
        ],
    )


def services(bookings, page):
    meta, rows = page_of(bookings.order_by("-start", "pk"), page)
    return dict(
        **meta,
        services=[
            dict(
                start=start,
                subject=display_public(subject),
                state=state if state in STATES else "État non classé",
            )
            for start, subject, state in rows.values_list(
                "start", "quote__offer__subject__title", "state"
            )
        ],
    )


def changes(owner, role, page):
    labels = COMMON | TEACHER if role == "teacher" else COMMON
    events = Event.objects.filter(
        resource=owner.pk, action__in=list(labels), actor__fixture=False
    )
    meta, rows = page_of(events.order_by("-created", "pk"), page)
    return dict(
        **meta,
        changes=[
            dict(at=stamp, label=labels[action])
            for stamp, action in rows.values_list("created", "action")
        ],
    )


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and s.sms_verified
        and not s.owner.fixture
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    limit(f"account-records:{s.owner_id}", 90, 60)
    if p == ROOT:
        require(not d)
        return listing(r.query_params)
    require(not r.query_params and set(d) == {"role", "reason", "section", "page"})
    role, reason, section, page = d["role"], d["reason"], d["section"], d["page"]
    require(
        section in SECTIONS
        and reason in REASONS
        and type(page) is int
        and 1 <= page <= 99999999
    )
    fields = ["pk", "active", "created"]
    if role == "teacher" and section == "profile":
        fields.extend(["approved", "reason", "calendar"])
    owner = one(accounts(role).only(*fields), pk=id)
    bookings = Booking.objects.filter(
        tutor__fixture=False,
        quote__parent__fixture=False,
        quote__offer__tutor_id=F("tutor_id"),
        child__owner_id=F("quote__parent_id"),
    ).filter(**({"tutor": owner} if role == "teacher" else {"quote__parent": owner}))
    if section == "profile":
        details = summary(owner, role, bookings, page)
    elif section == "services":
        details = services(bookings, page)
    else:
        details = changes(owner, role, page)
    audit(
        s.owner,
        f"Consultation dossier · {SECTIONS[section]} · {REASONS[reason]}",
        owner,
    )
    return dict(active=owner.active, created=owner.created, **details)
