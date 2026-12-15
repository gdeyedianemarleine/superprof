"""Forfaits familiaux. Aucune réservation ou opération financière implicite."""

from datetime import date

from django.db import transaction
from django.db.models import Count, Q, F, Sum
from django.utils import timezone

from .common import audit, limit, now, one, require
from .models import Child, Settlement, Subject
from .package_models import LessonPackage, PackageUse

ROUTES = {"me/packages": "GET POST", "me/packages/<uuid:id>/close": "POST"}


@transaction.atomic
def consume(b):
    """La transaction de validation détient déjà le verrou de la séance."""
    if b.state != "Terminée":
        return False
    day = timezone.localdate(b.start)
    package = (
        LessonPackage.objects.select_for_update(of=("self",))
        .filter(
            child_id=b.child_id,
            child__owner_id=b.quote.parent_id,
            subject=b.quote.filters["subject"],
            start__lte=day,
            end__gte=day,
            closed=None,
        )
        .first()
    )
    if not package or package.uses.filter(restored=None).count() >= package.quota:
        return False
    _, created = PackageUse.objects.get_or_create(
        booking=b, defaults={"package": package}
    )
    if created:
        audit(b.quote.parent, "Unité de suivi décomptée", package)
    return created


@transaction.atomic
def restore(b):
    """Appelé uniquement après confirmation externe du remboursement intégral."""
    entry = PackageUse.objects.filter(booking=b, restored=None).first()
    if not entry:
        return False
    # Seules les écritures vérifiées et liées à une demande confirmée font foi.
    from .settlements import verified

    proofs = Settlement.objects.filter(
        checkout__in=verified(False).filter(booking=b),
        refund__state="confirmed",
        refund__checkout_id=F("checkout_id"),
        refund__amount=F("amount"),
    )
    if proofs.aggregate(total=Sum("amount"))["total"] != b.quote.price["total"]:
        return False
    package = LessonPackage.objects.select_for_update().get(pk=entry.package_id)
    changed = PackageUse.objects.filter(pk=entry.pk, restored=None).update(
        restored=now()
    )
    if changed:
        audit(None, "Unité de suivi restituée", package, b.quote.parent)
    return bool(changed)


def rows(owner):
    return (
        LessonPackage.objects.filter(child__owner=owner)
        .select_related("child")
        .annotate(
            used=Count("uses", filter=Q(uses__restored__isnull=True)),
            restored=Count("uses", filter=Q(uses__restored__isnull=False)),
        )
        .order_by("-start", "pk")
    )


def status(package, today):
    if package.closed:
        return "closed"
    if package.end < today:
        return "expired"
    if package.start > today:
        return "upcoming"
    if package.used >= package.quota:
        return "exhausted"
    return "active"


def view(p, today):
    return dict(
        id=str(p.pk),
        child=str(p.child_id),
        nickname=p.child.nickname,
        subject=p.subject,
        start=p.start.isoformat(),
        end=p.end.isoformat(),
        quota=p.quota,
        used=p.used,
        restored=p.restored,
        remaining=p.quota - p.used,
        status=status(p, today),
    )


def parse(day):
    require(isinstance(day, str))
    value = date.fromisoformat(day)
    require(value.isoformat() == day)
    return value


@transaction.atomic
def handle(r, p, id, s, d):
    require(s.role == "parent", "Accès réservé au parent.", 403)
    require(not r.query_params)
    today = timezone.localdate(now())
    owner = s.owner
    subjects = Subject.objects.filter(active=True).order_by("title")
    if r.method == "GET":
        require(not d)
        return dict(
            items=[view(row, today) for row in rows(owner)],
            subjects=list(subjects.values_list("title", flat=True)),
        )
    limit(f"packages:{owner.pk}", 40, 600)
    if p.endswith("/close"):
        require(not d)
        package = one(
            LessonPackage.objects.select_for_update(of=("self",)),
            pk=id,
            child__owner=owner,
        )
        if not package.closed:
            require(package.end >= today, "Ce forfait a déjà expiré.", 409)
            package.closed = now()
            package.save(update_fields=["closed"])
            audit(owner, "Forfait de suivi clôturé", package)
    else:
        require(set(d) == {"child", "subject", "quota", "start", "end"})
        require(isinstance(d["child"], str) and isinstance(d["subject"], str))
        require(
            type(d["quota"]) is int and 1 <= d["quota"] <= 100,
            "Choisissez de 1 à 100 séances.",
        )
        start, end = parse(d["start"]), parse(d["end"])
        require(
            today <= start <= end and (end - start).days < 366,
            "Choisissez une période à partir d’aujourd’hui, dans la limite de 366 jours.",
        )
        require(
            subjects.filter(title=d["subject"]).exists(),
            "Choisissez une matière active.",
        )
        # Deux sessions du même foyer peuvent créer un forfait simultanément.
        child = one(Child.objects.select_for_update(), owner=owner, pk=d["child"])
        overlaps = LessonPackage.objects.filter(
            child=child,
            subject=d["subject"],
            closed=None,
            start__lte=end,
            end__gte=start,
        )
        package = overlaps.filter(start=start, end=end, quota=d["quota"]).first()
        if not package:
            require(
                not overlaps.exists(),
                "Un forfait couvre déjà cette période pour cet enfant et cette matière.",
                409,
            )
            package = LessonPackage.objects.create(
                child=child,
                subject=d["subject"],
                start=start,
                end=end,
                quota=d["quota"],
            )
            audit(owner, "Forfait de suivi créé", package)
    return view(rows(owner).get(pk=package.pk), today)
