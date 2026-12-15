"""Renouvellements consentis, sans prélèvement ni appel au prestataire."""

from datetime import timedelta

from django.db import transaction
from django.db.models import Q

from .common import audit, limit, now, one, require
from .models import Account, Session
from .plan_models import Enrollment, Plan
from .refund_models import PlanRefund
from .renewal_models import RenewalPolicy
from .subscription_monitor import verified_payments

ROUTES = {"me/renewal": "GET POST"}


def _eligible(entry):
    if entry.mode == "free":
        return entry.quote == entry.revision.terms["price"] == 0
    return (
        entry.mode == "paid"
        and verified_payments().filter(enrollment=entry).exists()
        and not PlanRefund.objects.filter(
            payment__enrollment=entry, state__in=["pending", "approved", "confirmed"]
        ).exists()
    )


def _current(owner):
    return (
        Enrollment.objects.filter(owner=owner)
        .select_related("revision", "revision__plan")
        .order_by("-created", "-pk")
        .first()
    )


def _published(entry):
    plan = entry.revision.plan
    return plan.published and plan.version == entry.revision.version


def _view(owner, policy, entry):
    enabled = bool(policy and policy.enabled)
    eligible = False
    if enabled:
        entry = policy.enrollment
        if entry.mode == "quote":
            reason = (
                "Le devis est prêt. Le règlement reste à confirmer dans vos formules."
            )
        elif entry.cancelled or not _published(entry):
            reason = "La formule a changé ou a été annulée. Aucun renouvellement prévu."
        else:
            reason = "Le renouvellement gratuit ou la préparation du devis aura lieu à l’échéance."
    elif not entry or entry.cancelled or entry.expires <= now():
        reason = "Aucune formule active à renouveler."
    elif not _published(entry):
        reason = "Cette version de la formule n’est plus proposée."
    elif not _eligible(entry):
        reason = "Seule une formule gratuite ou payée sans demande de remboursement peut être renouvelée."
    else:
        eligible = True
        reason = (
            "À chaque échéance, un devis au tarif affiché sera préparé sans reconduire les coupons. Chaque paiement exige votre accord."
            if entry.quote
            else "La formule gratuite sera renouvelée à chaque échéance si ses conditions restent inchangées."
        )
    terms = entry.revision.terms if entry else {}
    return dict(
        enabled=enabled,
        eligible=eligible,
        version=policy.version if policy else 0,
        enrollment=entry.pk if entry else None,
        amount=terms.get("price", 0),
        days=terms.get("days", 0),
        name=terms.get("name", ""),
        expires=entry.expires if entry else None,
        reason=reason,
    )


@transaction.atomic
def handle(r, p, id, s, d):
    require(
        s.role == "parent" and s.sms_verified and not s.owner.fixture,
        "Connexion parent requise.",
        403,
    )
    require(not r.query_params)
    limit(f"renewal:{s.owner_id}", 60, 60)
    owner = one(
        Account.objects.select_for_update(),
        pk=s.owner_id,
        active=True,
        fixture=False,
        roles__contains=["parent"],
    )
    require(
        Session.objects.filter(
            pk=s.pk, owner=owner, role="parent", sms_verified=True, expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    policy = (
        RenewalPolicy.objects.filter(owner=owner)
        .select_related("enrollment__revision__plan")
        .first()
    )
    entry = _current(owner)
    if r.method == "GET":
        require(not d)
        return _view(owner, policy, entry)
    enable = d.get("enabled")
    require(type(enable) is bool and type(d.get("version")) is int)
    require(
        set(d)
        == (
            {"enabled", "version", "amount", "days", "enrollment"}
            if enable
            else {"enabled", "version"}
        )
    )
    require(
        d["version"] == (policy.version if policy else 0),
        "Option modifiée. Actualisez.",
        409,
    )
    if enable:
        require(
            type(d["amount"]) is int
            and type(d["days"]) is int
            and isinstance(d["enrollment"], str)
        )
        require(
            entry
            and str(entry.pk) == d["enrollment"]
            and not (policy and policy.enabled),
            "Vérifiez votre adhésion.",
            409,
        )
        entry.revision.plan = one(
            Plan.objects.select_for_update(), pk=entry.revision.plan_id
        )
        view = _view(owner, policy, entry)
        require(
            view["eligible"]
            and view["amount"] == d["amount"]
            and view["days"] == d["days"],
            "Conditions modifiées ou indisponibles.",
            409,
        )
    else:
        require(policy and policy.enabled, "Renouvellement déjà désactivé.", 409)
    if not policy:
        policy = RenewalPolicy(owner=owner)
    else:
        policy.version += 1
    if enable:
        policy.enrollment = entry
    policy.enabled = enable
    policy.save()
    audit(
        owner,
        "Renouvellement activé" if enable else "Renouvellement désactivé",
        policy.enrollment,
        owner,
    )
    return _view(owner, policy, entry)


@transaction.atomic
def process_owner(owner_id):
    # Même verrou que subscribe, la révocation et la confirmation de paiement.
    owner = (
        Account.objects.select_for_update(skip_locked=True).filter(pk=owner_id).first()
    )
    if not owner:
        return "skipped"
    policy = (
        RenewalPolicy.objects.filter(owner=owner, enabled=True)
        .select_related("enrollment__revision")
        .first()
    )
    if not policy:
        return "skipped"
    entry = policy.enrollment
    stamp = now()
    if entry.expires > stamp and not entry.cancelled:
        return "skipped"
    plan = (
        Plan.objects.select_for_update(skip_locked=True)
        .filter(pk=entry.revision.plan_id)
        .first()
    )
    if not plan:
        return "skipped"
    entry.revision.plan = plan
    current = _current(owner)
    valid = (
        owner.active
        and "parent" in owner.roles
        and not owner.fixture
        and current == entry
        and not entry.cancelled
        and _published(entry)
        and _eligible(entry)
        and not Enrollment.objects.filter(owner=owner)
        .exclude(pk=entry.pk)
        .filter(
            Q(expires__gt=stamp, cancelled=None)
            | Q(payment__state__in=["pending", "review"])
        )
        .exists()
    )
    if not valid:
        policy.enabled = False
        label = "Renouvellement suspendu. Vérifiez vos formules."
    else:
        terms = entry.revision.terms
        price = terms["price"]
        policy.enrollment = Enrollment.objects.create(
            owner=owner,
            revision=entry.revision,
            mode="quote" if price else "free",
            quote=price,
            expires=stamp + timedelta(days=terms["days"]),
        )
        label = (
            "Devis de renouvellement disponible. Paiement à confirmer."
            if price
            else "Formule gratuite renouvelée"
        )
    policy.version += 1
    policy.save(update_fields=["version", "enabled", "enrollment"])
    audit(None, label, policy.enrollment, owner)
    if not valid:
        return "suspended"
    return "quoted" if price else "renewed"


BATCH_SIZE = 100


def due_policies(cutoff):
    return (
        RenewalPolicy.objects.filter(enabled=True, created__lte=cutoff)
        .filter(
            Q(enrollment__expires__lte=cutoff) | Q(enrollment__cancelled__isnull=False)
        )
        .order_by("pk")
    )


def process_due():
    """Parcourir chaque politique au plus une fois, même si un lot entier échoue."""
    due = due_policies(now())
    summary = dict(processed=0, renewed=0, quoted=0, suspended=0, skipped=0, failed=0)
    cursor = None
    while True:
        page = due if cursor is None else due.filter(pk__gt=cursor)
        batch = list(page.values_list("pk", "owner_id")[:BATCH_SIZE])
        for cursor, owner_id in batch:
            summary["processed"] += 1
            # La transaction propre à chaque famille est annulée avant ce catch.
            # Une panne lors de la lecture du lot reste une erreur de la tâche.
            try:
                outcome = process_owner(owner_id)
            except Exception:
                summary["failed"] += 1
            else:
                summary[outcome] += 1
        if len(batch) < BATCH_SIZE:
            return summary
