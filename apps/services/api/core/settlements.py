"""F51/F52. Suivi en XOF, sans ordre de transfert ni confirmation HTTP."""

from dataclasses import dataclass
from hashlib import sha256
import re
from uuid import UUID

from django.conf import settings
from django.db import transaction, IntegrityError
from django.db.models import BigIntegerField, Count, Exists, OuterRef, Sum, Subquery
from django.db.models.functions import Cast, Coalesce

from .common import Failure, audit, limit, now, one, open_box, require, seal
from .jeko import METHODS
from .models import Booking, Checkout, Event, Refund, Settlement, Session, Ticket
from .public_text import clean_public

ROUTES = {
    "payments/<uuid:id>/refunds": "GET POST",
    "admin/refunds": "GET",
    "admin/refunds/<uuid:id>/decline": "POST",
    "me/earnings": "GET",
}
PAGE_SIZE = 20


def verified(fixture):
    evidence = Event.objects.filter(
        resource=OuterRef("booking_id"),
        actor__isnull=True,
        recipient_id=OuterRef("booking__quote__parent_id"),
        action="Confirmé par Jèko",
    )
    return Checkout.objects.filter(
        Exists(evidence),
        state="success",
        request_id__isnull=False,
        method__in=METHODS,
        amount__gt=0,
        amount=Cast("booking__quote__price__total", BigIntegerField()),
        booking__payment="Confirmé par Jèko",
        booking__quote__parent__fixture=fixture,
        booking__tutor__fixture=fixture,
    )


def balance(qs):
    # Sous-requêtes indépendantes pour éviter le produit demandes × versements.
    def total(rows, field="amount"):
        sums = (
            rows.filter(checkout=OuterRef("pk"))
            .values("checkout")
            .annotate(n=Sum(field))
            .values("n")
        )
        return Coalesce(Subquery(sums), 0, output_field=BigIntegerField())

    transfers = Settlement.objects.filter(refund__isnull=True)
    return qs.annotate(
        pending=total(Refund.objects.filter(state="pending")),
        refunded=total(Settlement.objects.filter(refund__isnull=False)),
        paid=total(transfers),
        commission=total(transfers, "commission"),
        disputed=Exists(
            Ticket.objects.filter(booking_id=OuterRef("booking_id")).exclude(
                state="Clôturé"
            )
        ),
    )


def unallocated(c):
    value = c.amount - c.pending - c.refunded - c.paid - c.commission
    require(value >= 0, "Rapprochement nécessaire.", 409)
    return value


def earnings(s):
    require(s.role == "teacher", "Accès réservé au répétiteur.", 403)
    rows = balance(
        verified(s.owner.fixture).filter(booking__tutor=s.owner)
    ).select_related("booking")
    totals = dict(
        gross=0,
        disputed=0,
        confirmed=0,
        pending=0,
        refunded=0,
        commission=0,
        paid=0,
        remaining=0,
    )
    for c in rows.only("amount", "booking__state").iterator():
        totals["gross"] += c.amount
        totals["confirmed"] += 1
        for key in ("pending", "refunded", "commission", "paid"):
            totals[key] += getattr(c, key)
        held = c.disputed or c.booking.state != "Terminée"
        totals["disputed" if held else "remaining"] += unallocated(c)
    return dict(currency="XOF", **totals)


def serialize(item, admin=False):
    result = dict(
        id=item.pk,
        amount=item.amount,
        created=item.created,
        state=item.state,
        reason=open_box(item.reason),
        decision=open_box(item.decision) if item.decision else "",
    )
    if admin:
        result.update(
            reference="MP-" + item.checkout_id.hex.upper(), version=item.version
        )
    return result


def queue(params, fixture):
    page = params.get("page", "1")
    state = params.get("state", "pending")
    require(
        set(params) <= {"page", "state"}
        and all(len(params.getlist(key)) == 1 for key in params)
        and state in {"pending", "confirmed", "declined"}
        and re.fullmatch("[1-9][0-9]{0,7}", page)
    )
    rows = Refund.objects.filter(checkout__in=verified(fixture), state=state)
    if state == "pending":
        rows = rows.order_by("created", "pk")
    else:
        rows = rows.order_by("-created", "-pk")
    metrics = rows.aggregate(total=Count("pk"), amount=Sum("amount", default=0))
    count = metrics["total"]
    pages = max(1, (count + PAGE_SIZE - 1) // PAGE_SIZE)
    page = min(pages, int(page))
    offset = (page - 1) * PAGE_SIZE
    return dict(
        total=count,
        amount=metrics["amount"],
        state=state,
        page=page,
        pages=pages,
        items=[serialize(r, True) for r in rows[offset : offset + PAGE_SIZE]],
    )


def text(value):
    content = clean_public(value, 300)
    require(
        len(content) >= 10,
        "Précisez le motif en 10 à 300 caractères, sans données personnelles.",
    )
    return seal(content)


def lock_checkout(booking_id, fixture, parent=None):
    bookings = Booking.objects.select_for_update().filter(
        pk=booking_id, tutor__fixture=fixture, quote__parent__fixture=fixture
    )
    if parent:
        bookings = bookings.filter(quote__parent=parent)
    b = one(bookings.select_for_update(of=("self",)))
    c = one(verified(fixture).select_for_update(of=("self",)), booking=b)
    return b, balance(Checkout.objects.filter(pk=c.pk)).get()


def advance(c):
    c.version += 1
    c.save(update_fields=["version"])


def decline(s, id, d):
    require(set(d) == {"version", "decision"} and type(d["version"]) is int)
    item = one(
        Refund.objects.filter(checkout__in=verified(s.owner.fixture)).select_related(
            "checkout"
        ),
        pk=id,
    )
    b, c = lock_checkout(item.checkout.booking_id, s.owner.fixture)
    item = one(Refund.objects.select_for_update(), pk=id, checkout=c)
    require(
        item.state == "pending" and item.version == d["version"],
        "Dossier déjà traité.",
        409,
    )
    item.decision = text(d["decision"])
    item.state = "declined"
    item.version += 1
    item.save(update_fields=["state", "version", "decision"])
    advance(c)
    audit(s.owner, "Remboursement refusé", item, b.quote.parent)
    return dict(state=item.state)


@transaction.atomic
def handle(r, p, id, s, d):
    if p == "admin/refunds":
        require(not d)
    else:
        require(not r.query_params)
    if p == "me/earnings":
        require(not d)
        return earnings(s)
    if p.startswith("admin/"):
        require(
            s.role == "admin"
            and s.owner.roles == ["admin"]
            and (not settings.EXTERNAL if s.owner.fixture else s.sms_verified),
            "Administration interdite.",
            403,
        )
        if p == "admin/refunds":
            return queue(r.query_params, s.owner.fixture)
        return decline(s, id, d)

    require(
        s.role == "parent" and s.sms_verified and not s.owner.fixture,
        "Connexion par SMS requise.",
        403,
    )
    b, c = lock_checkout(id, False, s.owner)
    require(
        Session.objects.filter(
            pk=s.pk, owner=s.owner, role="parent", sms_verified=True, expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    if r.method == "POST":
        limit("refund:" + str(s.owner_id), 10, 600)
        require(
            set(d) == {"amount", "reason", "version"}
            and type(d["version"]) is int
            and type(d["amount"]) is int
            and d["amount"] > 0
        )
        require(d["version"] == c.version, "Paiement modifié. Actualisez.", 409)
        require(
            d["amount"] <= unallocated(c), "Montant supérieur au solde disponible.", 409
        )
        item = Refund.objects.create(
            checkout=c, amount=d["amount"], reason=text(d["reason"])
        )
        c.pending += item.amount
        advance(c)
        audit(s.owner, "Remboursement demandé", item)
    else:
        require(not d)
    return dict(
        version=c.version,
        amount=c.amount,
        available=unallocated(c),
        items=[serialize(item) for item in c.refunds.order_by("-created", "pk")],
    )


@dataclass(frozen=True)
class VerifiedProof:
    """Résultat d'une vérification externe de la transaction et du bénéficiaire."""

    request_id: UUID
    beneficiary: UUID
    external_id: str
    status: str
    currency: str
    amount: int
    commission: int = 0
    refund_id: UUID | None = None


def record_confirmation(evidence, *, verify, payout_check=None, dry_run=False):
    """Point interne réservé au futur adaptateur authentifié. Aucun appelant HTTP.

    verify doit authentifier les octets auprès du partenaire et retourner une
    VerifiedProof. Seules les empreintes sont conservées. Aucun connecteur actif.
    """
    require(type(evidence) is bytes and 0 < len(evidence) <= 65536 and callable(verify))
    require(not dry_run or payout_check is not None)
    proof = verify(evidence)
    require(
        not payout_check
        or (isinstance(proof, VerifiedProof) and proof.refund_id is None)
    )
    require(
        isinstance(proof, VerifiedProof)
        and proof.status == "success"
        and proof.currency == "XOF"
        and isinstance(proof.request_id, UUID)
        and isinstance(proof.beneficiary, UUID)
        and isinstance(proof.external_id, str)
        and re.fullmatch(r"[A-Za-z0-9_-]{1,128}", proof.external_id)
        and type(proof.amount) is int
        and proof.amount > 0
        and type(proof.commission) is int
        and proof.commission >= 0
        and (
            proof.refund_id is None
            or (isinstance(proof.refund_id, UUID) and not proof.commission)
        ),
        "Confirmation externe invalide.",
        409,
    )
    try:
        return _post(proof, sha256(evidence).hexdigest(), payout_check, dry_run)
    except IntegrityError:
        raise Failure("Preuve déjà affectée.", 409) from None


def reserve_proof(external_hash, evidence_hash, other):
    """Sérialiser la consommation des preuves entre les deux registres."""
    from django.db import connection
    from django.db.models import Q

    with connection.cursor() as cursor:
        for key in sorted({int(v[:15], 16) for v in (external_hash, evidence_hash)}):
            cursor.execute("SELECT pg_advisory_xact_lock(%s)", [key])
    require(
        not other.objects.filter(
            Q(external_hash=external_hash) | Q(evidence_hash=evidence_hash)
        ).exists(),
        "Preuve déjà affectée.",
        409,
    )


@transaction.atomic
def _post(proof, fingerprint, payout_check, dry_run):
    checkout = one(verified(False), request_id=proof.request_id)
    b, c = lock_checkout(checkout.booking_id, False)
    require(
        c.request_id == proof.request_id
        and proof.beneficiary == (b.quote.parent_id if proof.refund_id else b.tutor_id),
        "Bénéficiaire ou transaction incohérent.",
        409,
    )
    fields = dict(
        checkout_id=c.pk,
        refund_id=proof.refund_id,
        amount=proof.amount,
        commission=proof.commission,
        external_hash=sha256(proof.external_id.encode()).hexdigest(),
        evidence_hash=fingerprint,
    )
    from .refund_models import PlanRefund

    reserve_proof(fields["external_hash"], fingerprint, PlanRefund)
    prior = Settlement.objects.filter(external_hash=fields["external_hash"]).first()
    if prior:
        require(
            all(getattr(prior, k) == v for k, v in fields.items()),
            "Confirmation contradictoire.",
            409,
        )
        return prior
    if proof.refund_id:
        item = one(Refund.objects.select_for_update(), pk=proof.refund_id, checkout=c)
        require(
            item.state == "pending" and proof.amount == item.amount,
            "Demande incompatible.",
            409,
        )
        unallocated(c)
        item.state = "confirmed"
        item.version += 1
        item.save(update_fields=["state", "version"])
    else:
        require(
            not c.disputed
            and b.state == "Terminée"
            and not c.pending
            and proof.amount + proof.commission <= unallocated(c),
            "Versement incompatible avec le solde ou le dossier.",
            409,
        )
    if payout_check is not None:
        require(
            not Settlement.objects.filter(evidence_hash=fingerprint).exists(),
            "Preuve déjà affectée.",
            409,
        )
        payout_check(b, c, proof)
        if dry_run:
            return None
    entry = Settlement.objects.create(**fields)
    advance(c)
    if proof.refund_id:
        audit(None, "Remboursement confirmé", item, b.quote.parent)
        # Même un remboursement partiel invalide le net de la demande d'origine.
        # Ne modifier la demande qu'après inscription d'une preuve définitive.
        withdrawal = (
            c.withdrawals.select_for_update()
            .filter(state__in=("pending", "approved"))
            .first()
        )
        if withdrawal:
            withdrawal.state = "cancelled"
            withdrawal.decided_at = now()
            withdrawal.decision = seal(
                "Solde modifié après un remboursement confirmé. Rapprochement manuel nécessaire."
            )
            withdrawal.version += 1
            withdrawal.save(
                update_fields=["state", "decided_at", "decision", "version"]
            )
            audit(None, "Retrait clôturé après remboursement", withdrawal, b.tutor)
        if c.refunded + proof.amount == c.amount:
            from . import packages

            packages.restore(b)
    else:
        audit(None, "Versement confirmé", entry, b.tutor)
    return entry
