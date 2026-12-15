"""Copie JSON des données du titulaire. Jamais de fichier partagé ou d’URL publique."""

from cryptography.fernet import InvalidToken
from django.db.models import F, Q

from .common import Failure, now, open_box
from .models import Booking, Child, Consent, Document, Home, Offer, VerifiedEmail


def rows(qs, *fields):
    return list(qs.order_by("created", "pk").values("created", *fields))


def personal_export(owner):
    email = VerifiedEmail.objects.filter(owner=owner).first()
    try:
        address = open_box(email.address) if email else None
    except InvalidToken:
        raise Failure("Adresse indisponible. Contactez l’assistance.", 503) from None

    # Projeter les champs nécessaires en SQL. Aucun nom de tiers, identifiant de
    # paiement, contenu de discussion ou renseignement de rendez-vous dans la copie.
    lessons = (
        Booking.objects.filter(Q(quote__parent=owner) | Q(tutor=owner))
        .order_by("start", "pk")
        .values(
            "quote__parent_id",
            "quote__filters__subject",
            "quote__filters__duration",
            "quote__price__total",
            "start",
            "closed",
            "state",
            "payment",
        )
    )
    bookings = [
        dict(
            role="parent" if row["quote__parent_id"] == owner.pk else "teacher",
            subject=row["quote__filters__subject"],
            duration=row["quote__filters__duration"],
            total_xof=row["quote__price__total"],
            start=row["start"],
            closed=row["closed"],
            state=row["state"],
            payment=row["payment"],
        )
        for row in lessons
    ]
    return dict(
        schema="minprof.personal.v1",
        generated_at=now(),
        account=dict(
            created=owner.created,
            name=owner.name,
            phone=owner.phone,
            email=address,
            email_verified_at=email.verified_at if email else None,
            roles=owner.roles,
            bio=owner.bio,
            language=owner.language,
            approved=owner.approved,
        ),
        consents=rows(
            Consent.objects.filter(owner=owner), "purpose", "version", "granted"
        ),
        learners=rows(Child.objects.filter(owner=owner), "nickname", "grade", "goal"),
        addresses=rows(
            Home.objects.filter(owner=owner), "label", "area", "confirmed", "archived"
        ),
        offers=rows(
            Offer.objects.filter(tutor=owner).annotate(title=F("subject__title")),
            "title",
            "grade",
            "area",
            "hourly",
            "travel",
            "durations",
            "radius",
            "active",
        ),
        calendar=owner.calendar,
        bookings=bookings,
        documents=rows(Document.objects.filter(owner=owner), "kind"),
        requests=rows(owner.privacy_requests.all(), "kind", "state"),
        scope=(
            "Copie des données de compte, des consentements, du foyer, du calendrier, "
            "des offres et des réservations. Les justificatifs sont recensés sans "
            "leur contenu. Les échanges, les bilans, les positions précises et "
            "les données de tiers sont exclus. Contactez l’assistance pour toute "
            "demande complémentaire."
        ),
    )
