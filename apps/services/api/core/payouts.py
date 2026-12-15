"""Préparation des reversements. Aucun ordre bancaire."""

from base64 import b64decode
import json
import os
import re
from uuid import UUID

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
from .models import Event
from django.db import transaction
from django.db.models import F, OuterRef, Subquery
from .withdrawal_models import Withdrawal

from .common import Failure, date, now, require, limit, audit, seal
from .plan_refunds import _unique
from .settlements import (
    PAGE_SIZE,
    VerifiedProof,
    balance,
    record_confirmation,
    verified,
)

ROUTES = {"admin/payouts": "GET"}
READY = "À verser"


def preview(b, c):
    price = b.quote.price
    remaining = c.amount - c.paid - c.commission - c.refunded
    rate = price.get("commissionBps")
    commission = net = None
    if type(rate) is not int or not 0 <= rate < 10000:
        rate = None
    if c.disputed:
        status = "Litige ouvert"
    elif b.state != "Terminée":
        # Clôturer le ticket de sécurité ne rétablit pas la séance terminée.
        status = "Rapprochement manuel"
    elif c.pending:
        status = "Remboursement en attente"
    elif c.refunded or c.paid or c.commission or remaining <= 0:
        status = "Rapprochement manuel"
    elif not (b.tutor.active and b.tutor.approved and "teacher" in b.tutor.roles):
        status = "Répétiteur à vérifier"
    elif rate is None:
        status = "Taux absent du devis"
    elif (
        any(
            type(price.get(k)) is not int or price[k] < 0
            for k in ("course", "travel", "fee", "discount")
        )
        or price["fee"]
        or price["discount"]
        or price["course"] + price["travel"] != c.amount
    ):
        status = "Devis à vérifier"
    else:
        commission = (price["course"] * rate + 5000) // 10000
        net = remaining - commission
        status = READY if net > 0 else "Rapprochement manuel"
    return dict(
        booking=str(b.pk),
        request=str(c.request_id) if status == READY else "",
        beneficiary=str(b.tutor_id) if status == READY else "",
        at=b.start.isoformat(),
        gross=c.amount,
        refunded=c.refunded,
        paid=c.paid,
        pending=c.pending,
        commissionPaid=c.commission,
        remaining=remaining,
        commission=commission,
        net=net,
        rateBps=rate,
        status=status,
    )


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and not s.owner.fixture
        and s.sms_verified
        and r.headers.get("X-Mobile") != "1",
        "Administration interdite.",
        403,
    )
    limit(f"payouts:{s.owner_id}", 90, 60)
    params = r.query_params
    page = params.get("page", "1")
    require(
        not d
        and set(params) <= {"page"}
        and len(params.getlist("page")) <= 1
        and re.fullmatch("[1-9][0-9]{0,7}", page)
    )
    latest = Withdrawal.objects.filter(checkout=OuterRef("pk")).order_by(
        "-created", "-pk"
    )
    rows = (
        balance(verified(s.owner.fixture).filter(booking__state="Terminée"))
        .annotate(
            withdrawal_state=Subquery(latest.values("state")[:1]),
            withdrawal_amount=Subquery(latest.values("amount")[:1]),
            withdrawal_fee=Subquery(latest.values("commission")[:1]),
        )
        .exclude(amount=F("paid") + F("commission") + F("refunded"))
        .select_related("booking__quote", "booking__tutor")
        .order_by("booking__start", "pk")
    )
    total = rows.count()
    pages = max(1, (total + PAGE_SIZE - 1) // PAGE_SIZE)
    page = min(int(page), pages)
    offset = (page - 1) * PAGE_SIZE
    items = []
    for c in rows[offset : offset + PAGE_SIZE]:
        item = preview(c.booking, c)
        if (
            item["request"]
            and c.withdrawal_state == "approved"
            and (
                c.withdrawal_amount != item["net"]
                or c.withdrawal_fee != item["commission"]
            )
        ):
            item.update(
                request="",
                beneficiary="",
                status="Montants du retrait modifiés",
                net=None,
                commission=None,
            )
        if item["request"] and c.withdrawal_state not in (None, "approved"):
            item.update(
                request="",
                beneficiary="",
                status="Retrait non approuvé",
                net=None,
                commission=None,
            )
        if item["request"]:
            audit(s.owner, "Consultation des références de reversement", c)
        items.append(item)
    return dict(page=page, pages=pages, total=total, items=items)


@transaction.atomic
def confirm(evidence, *, dry_run=False):
    require(type(evidence) is bytes and 0 < len(evidence) <= 65536)
    try:
        public = Ed25519PublicKey.from_public_bytes(
            b64decode(os.environ["MINPROF_PAYOUT_PUBLIC_KEY"], validate=True)
        )
        envelope = json.loads(evidence.decode(), object_pairs_hook=_unique)
        require(type(envelope) is dict and set(envelope) == {"payload", "signature"})
        raw = b64decode(envelope["payload"], validate=True)
        public.verify(b64decode(envelope["signature"], validate=True), raw)
        data = json.loads(raw.decode(), object_pairs_hook=_unique)
        require(
            type(data) is dict
            and set(data)
            == {
                "type",
                "currency",
                "status",
                "amount",
                "commission",
                "issued_at",
                "beneficiary",
                "request_id",
                "external_id",
            }
            and data.pop("type") == "minprof.teacher-payout.v1"
            and all(
                type(v) is str
                for k, v in data.items()
                if k not in ("commission", "amount")
            )
        )
        issued = date(data.pop("issued_at"))
        for key in ("beneficiary", "request_id"):
            data[key] = UUID(data[key])
        proof = VerifiedProof(**data)
    except (
        InvalidSignature,
        ValueError,
        TypeError,
        KeyError,
        RecursionError,
        OverflowError,
    ):
        raise Failure("Attestation invalide ou clé publique absente.", 422) from None

    withdrawal = None
    earlier_payment = False

    def check(b, c, proof):
        nonlocal withdrawal, earlier_payment
        # Sous les verrous de la séance et de l’encaissement, comme les décisions.
        history = Withdrawal.objects.select_for_update().filter(checkout=c)
        withdrawal = history.order_by("-created", "-pk").first()
        if withdrawal:
            # Une preuve antérieure à toute demande peut être importée en retard.
            earlier_payment = not history.filter(created__lte=issued).exists()
            require(
                earlier_payment
                or (
                    withdrawal.state == "approved"
                    and withdrawal.decided_at <= issued
                    and withdrawal.amount == proof.amount
                    and withdrawal.commission == proof.commission
                ),
                "Demande de retrait non approuvée à la date du versement.",
                409,
            )
        result = preview(b, c)
        confirmed = Event.objects.filter(
            resource=b.pk,
            actor__isnull=True,
            recipient_id=b.quote.parent_id,
            action="Confirmé par Jèko",
            created__lte=issued,
        ).exists()
        require(
            confirmed
            and c.created <= issued <= now()
            and result["status"] == READY
            and result["net"] == proof.amount
            and result["commission"] == proof.commission,
            "Versement incompatible avec les conditions du dossier.",
            409,
        )

    settlement = record_confirmation(
        raw, verify=lambda _: proof, payout_check=check, dry_run=dry_run
    )

    if withdrawal and not dry_run and withdrawal.state in ("pending", "approved"):
        if earlier_payment:
            withdrawal.state = "cancelled"
            withdrawal.decided_at = now()
            withdrawal.decision = seal("Versement déjà effectué avant la demande.")
            audit(
                None,
                "Demande clôturée pour versement antérieur",
                withdrawal,
                withdrawal.checkout.booking.tutor,
            )
        else:
            withdrawal.state = "confirmed"
            withdrawal.settlement = settlement
        withdrawal.version += 1
        withdrawal.save(
            update_fields=["state", "settlement", "version", "decision", "decided_at"]
        )
    return settlement
