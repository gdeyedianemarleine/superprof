"""Remboursements après confirmation signée hors ligne, sans ordre de virement."""

from base64 import b64decode
from datetime import timedelta
from hashlib import sha256
import json
import os
import re
from uuid import UUID

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
from django.db import transaction, IntegrityError
from django.db.models import Q, Sum

from .common import Failure, audit, date, limit, now, one, open_box, require
from .models import Enrollment, Settlement, Session
from .refund_models import PlanRefund
from .settlements import text, reserve_proof
from .subscription_monitor import verified_payments

MINE = "me/plans/<uuid:id>/refunds"
ADMIN = "admin/plan-refunds"
HISTORY = "me/plan-payments"
PROOF = ADMIN + "/<uuid:id>/references"
ROUTES = {
    MINE: "GET POST",
    ADMIN: "GET",
    ADMIN + "/<uuid:id>/decision": "POST",
    HISTORY: "GET",
    PROOF: "GET",
}


def serialize(row):
    return dict(
        id=row.pk,
        version=row.version,
        created=row.created,
        state=row.state,
        amount=row.amount,
        reason=open_box(row.reason),
        decision=open_box(row.decision) if row.decision else "",
        name=row.payment.enrollment.revision.terms["name"],
    )


def lock(enrollment_id, owner=None):
    qs = Enrollment.objects.select_for_update(of=("self",)).select_related("revision")
    if owner:
        qs = qs.filter(owner=owner)
    item = one(qs, pk=enrollment_id)
    payment = one(
        verified_payments().select_for_update(of=("self",)),
        enrollment=item,
        paid_at__lte=now(),
    )
    return item, payment


def balance(item, payment):
    if item.cancelled or item.hour_uses.exists():
        return 0
    return (
        payment.amount
        - payment.refunds.filter(state="confirmed").aggregate(
            n=Sum("amount", default=0)
        )["n"]
    )


def check_amount(item, payment, amount):
    remaining = balance(item, payment)
    require(
        0 < amount <= remaining, "Solde insuffisant ou heures déjà consommées.", 409
    )
    require(
        not item.revision.terms.get("hours") or amount == payment.amount,
        "Les forfaits horaires non utilisés sont remboursables en totalité uniquement.",
        409,
    )
    return remaining


def advance(payment):
    payment.version += 1
    payment.save(update_fields=["version"])


@transaction.atomic
def handle(r, p, id, s, d):
    admin = p.startswith("admin/")
    require(
        not s.owner.fixture
        and s.sms_verified
        and (
            (
                s.role == "admin"
                and s.owner.roles == ["admin"]
                and r.headers.get("X-Mobile") != "1"
            )
            if admin
            else s.role == "parent"
        ),
        "Accès interdit.",
        403,
    )
    writing = r.method == "POST"
    limit(
        f"plan-refunds:{writing}:{s.owner_id}",
        20 if writing else 90,
        600 if writing else 60,
    )
    if p == PROOF:
        require(not d and not r.query_params)
        row = one(
            PlanRefund.objects.select_related("payment__enrollment").filter(
                payment__in=verified_payments()
            ),
            pk=id,
            state="approved",
        )
        audit(s.owner, "Consultation des références de remboursement", row)
        return dict(
            refund_id=row.pk,
            request_id=row.payment.request_id,
            beneficiary=row.payment.enrollment.owner_id,
            amount=row.amount,
            currency="XOF",
        )
    if p in (ADMIN, HISTORY):
        q = r.query_params
        require(
            not d
            and set(q) <= {"page"}
            and len(q.getlist("page")) <= 1
            and re.fullmatch("[1-9][0-9]{0,5}", q.get("page", "1"))
        )
        page = int(q.get("page", "1"))
        if p == HISTORY:
            orders = list(
                verified_payments()
                .filter(enrollment__owner=s.owner)
                .select_related("enrollment__revision")
                .order_by("-paid_at", "-pk")[(page - 1) * 20 : page * 20 + 1]
            )
            return dict(
                page=page,
                more=len(orders) > 20,
                items=[
                    dict(
                        enrollment=x.enrollment_id,
                        name=x.enrollment.revision.terms["name"],
                        amount=x.amount,
                        paid=x.paid_at,
                    )
                    for x in orders[:20]
                ],
            )
        rows = (
            PlanRefund.objects.filter(payment__in=verified_payments())
            .select_related("payment__enrollment__revision")
            .order_by("-created", "-pk")
        )
        items = list(rows[(page - 1) * 20 : page * 20 + 1])
        audit(s.owner, "Consultation des remboursements de formules", s.owner)
        return dict(
            items=[serialize(row) for row in items[:20]],
            page=page,
            more=len(items) > 20,
        )
    require(not r.query_params and (writing or not d))
    if writing:
        require(type(d.get("version")) is int)
    if admin:
        require(
            set(d) == {"version", "action", "decision"}
            and d["action"] in ("approve", "decline")
        )
        target = one(PlanRefund.objects.select_related("payment"), pk=id)
        item, payment = lock(target.payment.enrollment_id)
        row = one(payment.refunds.select_for_update(), pk=id)
        require(
            row.state == "pending" and row.version == d["version"],
            "Demande déjà traitée.",
            409,
        )
        approve = d["action"] == "approve"
        if approve:
            check_amount(item, payment, row.amount)
        row.state = "approved" if approve else "declined"
        row.decision = text(d["decision"])
        row.version += 1
        row.decided_at = now()
        row.save()
        advance(payment)
        audit(
            s.owner,
            (
                "Remboursement de formule accepté, en attente de preuve"
                if approve
                else "Remboursement de formule refusé"
            ),
            row,
            item.owner,
        )
        return dict(state=row.state)
    item, payment = lock(id, s.owner)
    require(
        Session.objects.filter(
            pk=s.pk, owner=s.owner, sms_verified=True, role="parent", expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    busy = payment.refunds.filter(state__in=["pending", "approved"]).exists()
    if writing:
        require(
            set(d) == {"version", "reason", "amount"}
            and type(d["amount"]) is int
            and d["amount"] > 0
        )
        require(
            not busy and payment.version == d["version"],
            "Paiement modifié ou dossier en cours.",
            409,
        )
        check_amount(item, payment, d["amount"])
        row = PlanRefund.objects.create(
            payment=payment, reason=text(d["reason"]), amount=d["amount"]
        )
        advance(payment)
        busy = True
        audit(s.owner, "Remboursement de formule demandé", row, s.owner)
    return dict(
        amount=payment.amount,
        version=payment.version,
        available=0 if busy else max(0, balance(item, payment)),
        fullOnly=bool(item.revision.terms.get("hours")),
        items=[
            serialize(row)
            for row in payment.refunds.select_related(
                "payment__enrollment__revision"
            ).order_by("-created", "-pk")
        ],
    )


def _unique(pairs):
    require(len(dict(pairs)) == len(pairs))
    return dict(pairs)


def record_confirmation(evidence, *, dry_run=False):
    """Accepter uniquement une attestation indépendante Ed25519."""
    require(type(evidence) is bytes and 0 < len(evidence) <= 65536)
    try:
        public = Ed25519PublicKey.from_public_bytes(
            b64decode(os.environ["MINPROF_REFUND_PUBLIC_KEY"], validate=True)
        )
        data = json.loads(evidence.decode(), object_pairs_hook=_unique)
        require(
            isinstance(data, dict)
            and set(data) == {"payload", "signature"}
            and all(isinstance(v, str) for v in data.values())
        )
        raw = b64decode(data["payload"], validate=True)
        public.verify(b64decode(data["signature"], validate=True), raw)
        proof = json.loads(raw.decode(), object_pairs_hook=_unique)
        require(
            isinstance(proof, dict)
            and set(proof)
            == {
                "type",
                "status",
                "currency",
                "request_id",
                "refund_id",
                "beneficiary",
                "amount",
                "external_id",
                "issued_at",
            }
        )
        require(
            proof["type"] == "minprof.plan-refund.v1"
            and proof["status"] == "success"
            and proof["currency"] == "XOF"
        )
        require(
            type(proof["amount"]) is int
            and proof["amount"] > 0
            and all(isinstance(v, str) for k, v in proof.items() if k != "amount")
        )
        require(re.fullmatch(r"[A-Za-z0-9_-]{1,128}", proof["external_id"]))
        stamp = date(proof["issued_at"])
        return _confirm(
            UUID(proof["refund_id"]),
            UUID(proof["request_id"]),
            UUID(proof["beneficiary"]),
            proof["amount"],
            stamp,
            sha256(proof["external_id"].encode()).hexdigest(),
            sha256(raw).hexdigest(),
            dry_run=dry_run,
        )
    except (
        ValueError,
        KeyError,
        TypeError,
        InvalidSignature,
        OverflowError,
        RecursionError,
    ):
        raise Failure("Attestation invalide ou clé publique absente.", 422) from None
    except IntegrityError:
        raise Failure("Preuve déjà affectée.", 409) from None


@transaction.atomic
def _confirm(
    refund_id, request_id, beneficiary, amount, stamp, external, fingerprint, *, dry_run
):
    target = one(PlanRefund.objects.select_related("payment"), pk=refund_id)
    item, payment = lock(target.payment.enrollment_id)
    row = one(payment.refunds.select_for_update(), pk=refund_id)
    require(
        payment.request_id == request_id
        and item.owner_id == beneficiary
        and row.amount == amount,
        "Transaction incohérente.",
        409,
    )
    if row.state == "confirmed":
        require(
            row.external_hash == external and row.evidence_hash == fingerprint,
            "Preuve contradictoire.",
            409,
        )
        return row
    current = now()
    require(
        row.state == "approved"
        and row.decided_at
        and row.decided_at <= stamp <= current
        and stamp >= current - timedelta(hours=24),
        "Approbation ou date invalide.",
        409,
    )
    remaining = check_amount(item, payment, amount)
    reserve_proof(external, fingerprint, Settlement)
    # Une simulation ne déclenche pas les contraintes uniques lors du save.
    # Contrôler aussi le registre des abonnements sous les mêmes verrous.
    require(
        not PlanRefund.objects.filter(
            Q(external_hash=external) | Q(evidence_hash=fingerprint)
        ).exists(),
        "Preuve déjà affectée.",
        409,
    )
    if dry_run:
        return row
    row.confirmed_at = current
    row.state = "confirmed"
    row.external_hash = external
    row.evidence_hash = fingerprint
    row.version += 1
    row.save()
    if remaining == amount:
        item.cancelled = current
        item.version += 1
        item.save(update_fields=["cancelled", "version"])
    advance(payment)
    audit(None, "Remboursement de formule confirmé", row, item.owner)
    return row
