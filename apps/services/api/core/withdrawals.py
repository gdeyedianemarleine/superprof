"""Retrait du net d’une séance. Le règlement est attesté séparément."""

import re
from uuid import UUID
from django.db import transaction
from django.db.models import Exists, OuterRef, F
from .common import audit, limit, now, one, open_box, require
from .models import Session
from .payouts import READY, preview
from .settlements import PAGE_SIZE, advance, balance, lock_checkout, text, verified
from .withdrawal_models import Withdrawal

MINE = "me/withdrawals"
ADMIN = "admin/withdrawals"
CANCEL = MINE + "/<uuid:id>/cancel"
DECIDE = ADMIN + "/<uuid:id>/decision"
ROUTES = {MINE: "GET POST", ADMIN: "GET", CANCEL: "POST", DECIDE: "POST"}
ACTIVE = ("pending", "approved", "confirmed")
STATES = (*ACTIVE, "cancelled", "declined")


def _row(c, item=None):
    detail = preview(c.booking, c)
    state = item.state if item else "available"
    if (
        state in ("pending", "approved")
        and detail["status"] == READY
        and (item.amount != detail["net"] or item.commission != detail["commission"])
    ):
        detail["status"] = "Montants du retrait modifiés"
    return dict(
        id=item.pk if item else None,
        booking=c.booking_id,
        state=state,
        version=item.version if item else c.version,
        at=c.booking.start,
        gross=c.amount,
        amount=item.amount if item else detail["net"],
        commission=item.commission if item else detail["commission"],
        reason=open_box(item.decision) if item and item.decision else "",
        created=item.created if item else None,
        decided=item.decided_at if item else None,
        confirmed=item.settlement.created if item and item.settlement_id else None,
        block=(
            detail["status"]
            if state in ("available", "pending", "approved")
            and detail["status"] != READY
            else ""
        ),
    )


def _list(s, params, admin):
    state = params.get("state", "pending" if admin else "available")
    page = params.get("page", "1")
    require(
        set(params) <= {"state", "page"}
        and all(len(params.getlist(key)) == 1 for key in params)
        and (state in STATES or (not admin and state == "available"))
        and re.fullmatch("[1-9][0-9]{0,7}", page)
    )
    payments = verified(False)
    if not admin:
        payments = payments.filter(booking__tutor_id=s.owner_id)
    available = state == "available"
    if available:
        active = Withdrawal.objects.filter(checkout_id=OuterRef("pk"), state__in=ACTIVE)
        rows = (
            balance(payments.filter(booking__state="Terminée"))
            .filter(
                ~Exists(active), amount__gt=F("paid") + F("commission") + F("refunded")
            )
            .select_related("booking__tutor", "booking__quote")
            .order_by("booking__start", "pk")
        )
    else:
        rows = Withdrawal.objects.filter(
            checkout__in=payments, state=state
        ).select_related("settlement")
        rows = (
            rows.order_by("created", "pk")
            if state == "pending"
            else rows.order_by("-created", "-pk")
        )
    total = rows.count()
    pages = max(1, (total + PAGE_SIZE - 1) // PAGE_SIZE)
    page = min(int(page), pages)
    offset = (page - 1) * PAGE_SIZE
    batch = list(rows[offset : offset + PAGE_SIZE])
    if available:
        items = [_row(c) for c in batch]
    else:
        current = (
            balance(payments)
            .select_related("booking__tutor", "booking__quote")
            .in_bulk([w.checkout_id for w in batch])
        )
        items = [
            _row(current[w.checkout_id], w) for w in batch if w.checkout_id in current
        ]
    return dict(page=page, pages=pages, total=total, items=items)


def _require_ready(b, c, amount):
    current = preview(b, c)
    require(
        b.state == "Terminée"
        and current["status"] == READY
        and amount == current["net"],
        "Séance indisponible ou solde modifié. Actualisez le registre.",
        409,
    )
    return current["commission"]


def _session(s):
    require(
        Session.objects.filter(
            pk=s.pk,
            owner=s.owner,
            role=s.role,
            expires__gt=now(),
            sms_verified=True,
            owner__active=True,
            owner__fixture=False,
            owner__roles__contains=[s.role],
        ).exists(),
        "Reconnectez-vous.",
        401,
    )


def _request(s, d):
    require(
        set(d) == {"booking", "amount", "version"}
        and type(d["amount"]) is int
        and d["amount"] > 0
        and isinstance(d["booking"], str)
    )
    booking = UUID(d["booking"])
    one(verified(False), booking_id=booking, booking__tutor=s.owner)
    b, c = lock_checkout(booking, False)
    _session(s)
    require(b.tutor_id == s.owner_id, "Séance indisponible.", 404)
    require(
        c.version == d["version"]
        and not c.withdrawals.filter(state__in=ACTIVE).exists(),
        "Séance déjà traitée ou modifiée. Actualisez.",
        409,
    )
    commission = _require_ready(b, c, d["amount"])
    item = Withdrawal.objects.create(
        checkout=c, amount=d["amount"], commission=commission
    )
    advance(c)
    audit(s.owner, "Retrait demandé", item, s.owner)
    return dict(id=item.pk, state=item.state)


def _decision(s, pk, d, admin):
    if admin:
        require(
            set(d) == {"version", "approve", "reason"} and type(d["approve"]) is bool
        )
        require(not d["approve"] or d["reason"] == "")
    else:
        require(set(d) == {"version"})
    allowed = verified(False)
    if not admin:
        allowed = allowed.filter(booking__tutor=s.owner)
    initial = one(
        Withdrawal.objects.select_related("checkout"), pk=pk, checkout__in=allowed
    )
    b, c = lock_checkout(initial.checkout.booking_id, False)
    _session(s)
    require(admin or s.owner_id == b.tutor_id, "Séance indisponible.", 404)
    item = one(Withdrawal.objects.select_for_update(), pk=pk, checkout=c)
    require(
        item.state == "pending" and d["version"] == item.version,
        "Demande déjà traitée.",
        409,
    )
    if not admin:
        item.state = "cancelled"
        label = "Demande de retrait annulée"
    elif d["approve"]:
        require(
            _require_ready(b, c, item.amount) == item.commission,
            "Commission modifiée. Vérifiez le devis.",
            409,
        )
        item.state = "approved"
        label = "Retrait approuvé. Versement à confirmer."
    else:
        item.state = "declined"
        item.decision = text(d["reason"])
        label = "Retrait refusé. Consultez le motif."
    item.decided_at = now()
    item.version += 1
    item.save(update_fields=["state", "decision", "decided_at", "version"])
    advance(c)
    audit(s.owner, label, item, b.tutor)
    return dict(id=item.pk, state=item.state)


@transaction.atomic
def handle(r, p, id, s, d):
    admin = p in (ADMIN, DECIDE)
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
            else s.role == "teacher"
        ),
        "Accès au registre interdit.",
        403,
    )
    if r.method == "GET":
        require(not d)
        limit(f"withdrawal-read:{s.owner_id}", 90, 60)
        return _list(s, r.query_params, admin)
    limit(f"withdrawal-write:{s.owner_id}", 60 if admin else 15, 600)
    require(not r.query_params and type(d.get("version")) is int)
    return _request(s, d) if p == MINE else _decision(s, id, d, admin)
