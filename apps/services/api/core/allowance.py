"""A182. Le débit concerne uniquement les minutes réservées de la séance terminée."""

from datetime import timedelta
from django.db import transaction
from django.db.models import Sum
from .allowance_models import AllowanceUse
from .common import audit, limit, now, one, require
from .models import Account, Block, Booking, Enrollment, Session, Ticket
from .subscription_monitor import verified_payments

ROUTES = {"me/allowance": "GET POST"}
COVERED = "Couvert par abonnement"


def available(owner, enrollment, stamp):
    start = enrollment.payment.paid_at
    return (
        Booking.objects.filter(
            quote__parent=owner,
            child__owner=owner,
            tutor__fixture=False,
            tutor__active=True,
            state="Terminée",
            start__gte=start,
            start__lt=stamp,
            closed__gte=start,
            closed__lte=stamp,
            payment="",
            checkout__isnull=True,
            allowanceuse__isnull=True,
        )
        .exclude(pk__in=Ticket.objects.exclude(state="Clôturé").values("booking_id"))
        .exclude(tutor_id__in=Block.objects.filter(owner=owner).values("target_id"))
        .exclude(tutor_id__in=Block.objects.filter(target=owner).values("owner_id"))
        .select_related("quote", "child")
    )


def duration(b, stamp):
    minutes = b.quote.price["duration"]
    require(type(minutes) is int and minutes in (60, 90, 120))
    return (
        minutes
        if b.start + timedelta(minutes=minutes) <= stamp and b.closed >= b.start
        else 0
    )


def view(b, minutes, applied):
    return dict(
        booking=b.pk,
        version=b.version,
        subject=b.quote.filters["subject"],
        start=b.start,
        minutes=minutes,
        learner=b.child.nickname,
        applied=applied,
    )


@transaction.atomic
def handle(r, p, id, s, d):
    require(
        s.role == "parent" and s.sms_verified and not s.owner.fixture,
        "Accès réservé au parent vérifié.",
        403,
    )
    require(not r.query_params)
    writing = r.method == "POST"
    if writing:
        require(
            set(d) == {"booking", "version", "minutes", "enrollment"}
            and type(d["version"]) is int
            and type(d["minutes"]) is int
            and all(isinstance(d[k], str) for k in ("booking", "enrollment"))
        )
        limit(f"allowance:{s.owner_id}", 50, 600)
    else:
        require(not d)
    # Le remboursement verrouille d'abord l'abonnement puis référence le
    # parent dans le journal. NO KEY UPDATE laisse passer cette référence
    # sans bloquer le remboursement qui détient le verrou attendu ici.
    owner = one(
        Account.objects.select_for_update(no_key=True),
        pk=s.owner_id,
        active=True,
        fixture=False,
        roles__contains=["parent"],
    )
    stamp = now()
    require(
        Session.objects.filter(
            pk=s.pk, owner=owner, role="parent", sms_verified=True, expires__gt=stamp
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    entries = (
        Enrollment.objects.filter(
            owner=owner,
            expires__gt=stamp,
            cancelled=None,
            pk__in=verified_payments()
            .filter(paid_at__lte=stamp)
            .values("enrollment_id"),
        )
        .select_for_update(of=("self",))
        .select_related("payment", "revision")
    )
    entry = entries.order_by("-created").first()
    # Lire les remboursements après prise du verrou. Le SELECT initial peut
    # avoir attendu une création concurrente sur le même abonnement.
    if (
        not entry
        or entry.payment.refunds.filter(
            state__in=["pending", "approved", "confirmed"]
        ).exists()
    ):
        require(not writing, "Aucun crédit horaire disponible.", 409)
        return dict(
            active=False,
            enrollment=None,
            total=0,
            used=0,
            remaining=0,
            expires=None,
            items=[],
        )
    terms = entry.revision.terms
    hours = terms.get("hours", 0)
    max_children = terms.get("children", 1)
    require(
        type(hours) is int
        and 0 <= hours <= 1000
        and type(max_children) is int
        and 1 <= max_children <= 50,
        "Conditions de la formule à vérifier.",
        409,
    )
    total = hours * 60
    uses = entry.hour_uses.all()
    used = uses.aggregate(n=Sum("minutes", default=0))["n"]
    children = set(uses.values_list("booking__child_id", flat=True))
    candidates = available(owner, entry, stamp)
    if len(children) >= max_children:
        candidates = candidates.filter(child_id__in=children)
    if writing:
        require(str(entry.pk) == d["enrollment"], "Abonnement modifié.", 409)
        booking = one(candidates.select_for_update(of=("self",)), pk=d["booking"])
        # Recontrôler après attente éventuelle du verrou de séance.
        require(candidates.filter(pk=booking.pk).exists(), "Séance indisponible.", 409)
        minutes = duration(booking, stamp)
        require(
            minutes
            and booking.version == d["version"]
            and minutes == d["minutes"]
            and minutes <= total - used
            and entry.expires > now(),
            "Séance modifiée ou solde insuffisant.",
            409,
        )
        AllowanceUse.objects.create(booking=booking, enrollment=entry, minutes=minutes)
        booking.payment = COVERED
        booking.version += 1
        booking.save(update_fields=["payment", "version"])
        audit(owner, "Heures décomptées de l’abonnement", booking, owner)
        audit(
            owner,
            "Cours couvert par abonnement, versement à vérifier",
            booking,
            booking.tutor,
        )
        return dict(used=used + minutes, remaining=total - used - minutes)
    items = []
    if total > used:
        for booking in candidates.order_by("-start", "-pk"):
            minutes = duration(booking, stamp)
            if minutes and minutes <= total - used:
                items.append(view(booking, minutes, False))
    items.extend(
        view(row.booking, row.minutes, True)
        for row in uses.filter(
            booking__child__owner=owner, booking__quote__parent=owner
        )
        .select_related("booking__child", "booking__quote")
        .order_by("-created")
    )
    return dict(
        active=True,
        enrollment=entry.pk,
        expires=entry.expires,
        total=total,
        used=used,
        remaining=total - used,
        items=items,
    )
