"""Résultat interne des commissions et dépenses saisies, hors comptabilité fiscale."""

import csv
from datetime import date
from hashlib import sha256
from io import StringIO
import re
from uuid import UUID

from cryptography.fernet import InvalidToken
from django.db import transaction
from django.db.models import Q, Sum, Count

from .billing import MAX_CSV
from .budget_target_models import BudgetTarget
from .common import audit, limit, now, one, open_box, require, seal
from .cost_models import CostEntry, CostProjection, MAX_COST, KINDS, REASONS
from .family_budget import period
from .settlements import Settlement, verified

ROOT = "admin/cost-ledger"
ROUTES = {ROOT: "GET POST"}
PAGE = 20
REFERENCE = r"[A-Z][A-Z0-9./_-]{2,39}"
STALE = "Registre modifié. Actualisez avant de recommencer."


def _fingerprint(reference):
    return sha256(("minprof/cost/" + reference).encode()).hexdigest()


def _amount(value, minimum=0):
    require(type(value) is int and minimum <= value <= MAX_COST)
    return value


def _post(actor, d, start, end, today):
    action = d.get("action")
    if action == "add":
        require(set(d) == {"action", "month", "day", "kind", "amount", "reference"})
        require(
            isinstance(d["day"], str)
            and re.fullmatch(r"20[0-9]{2}-[0-9]{2}-[0-9]{2}", d["day"])
        )
        day = date.fromisoformat(d["day"])
        require(
            start <= day < end and day <= today,
            "Date passée ou du jour requise dans le mois sélectionné.",
        )
        amount = _amount(d["amount"], 1)
        require(
            d["kind"] in KINDS
            and isinstance(d["reference"], str)
            and d["reference"].isascii()
        )
        ref = d["reference"].strip().upper()
        require(re.fullmatch(REFERENCE, ref), "Référence interne invalide.")
        record, created = CostEntry.objects.get_or_create(
            reference_hash=_fingerprint(ref),
            defaults=dict(day=day, amount=amount, kind=d["kind"], encrypted=seal(ref)),
        )
        if created:
            audit(actor, "Dépense inscrite", record)
        else:
            require(
                record.voided is None
                and (record.day, record.amount, record.kind)
                == (day, amount, d["kind"]),
                "Référence déjà utilisée. Contrôlez le journal.",
                409,
            )
        return
    version = d.get("version")
    require(type(version) is int and version >= 0)
    if action == "void":
        require(
            set(d) == {"action", "month", "id", "version", "reason"}
            and isinstance(d["id"], str)
            and d["reason"] in REASONS
        )
        row = one(
            CostEntry.objects.select_for_update(),
            pk=UUID(d["id"]),
            day__gte=start,
            day__lt=end,
        )
        if row.voided and row.version == version + 1 and row.reason == d["reason"]:
            return
        require(row.voided is None and version == row.version, STALE, 409)
        row.voided = now()
        row.reason = d["reason"]
        row.version += 1
        row.save(update_fields=["voided", "reason", "version"])
        audit(actor, "Écriture de dépense annulée", row)
        return
    require(action == "project" and set(d) == {"action", "month", "version", "amount"})
    require(start >= today.replace(day=1), "Prévision passée en lecture seule.", 409)
    amount = _amount(d["amount"])
    projection, created = CostProjection.objects.select_for_update().get_or_create(
        month=start, defaults=dict(amount=amount)
    )
    if created:
        require(version == 0, STALE, 409)
    else:
        require(version == projection.version, STALE, 409)
        if projection.amount == amount:
            return
        projection.amount = amount
        projection.version += 1
        projection.save(update_fields=["amount", "version", "updated"])
    audit(
        actor,
        f"Prévision de dépenses {start:%m/%Y} • révision {projection.version}",
        projection,
    )


def _view(row):
    try:
        ref = open_box(row.encrypted)
    except (ValueError, InvalidToken):
        ref = None
    require(
        isinstance(ref, str)
        and re.fullmatch(REFERENCE, ref)
        and _fingerprint(ref) == row.reference_hash,
        "Référence indisponible. Vérifiez le registre.",
        409,
    )
    return dict(
        id=row.pk,
        day=row.day,
        created=row.created,
        kind=row.kind,
        amount=row.amount,
        reference=ref,
        version=row.version,
        voided=row.voided,
        reason=row.reason,
    )


def _csv(rows):
    output = StringIO()
    writer = csv.writer(output, delimiter=";")
    writer.writerow(
        [
            "Date",
            "Référence",
            "Poste",
            "Montant XOF",
            "Retenu XOF",
            "Saisie GMT",
            "Annulation GMT",
            "Motif",
        ]
    )
    for i, row in enumerate(rows[: MAX_CSV + 1].iterator(chunk_size=250)):
        require(i < MAX_CSV, "Export limité à 5 000 écritures.")
        item = _view(row)
        writer.writerow(
            [
                row.day.isoformat(),
                item["reference"],
                {"charge": "Charge", "expense": "Dépense", "tax": "Taxe"}[row.kind],
                row.amount,
                0 if row.voided else row.amount,
                row.created.isoformat(),
                row.voided.isoformat() if row.voided else "",
                {
                    "mistake": "Erreur",
                    "duplicate": "Doublon",
                    "corrected": "Correction",
                    "": "",
                }[row.reason],
            ]
        )
    return output.getvalue()


@transaction.atomic
def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and not s.owner.fixture
        and s.sms_verified
        and r.headers.get("X-Mobile") != "1",
        "Administration Web vérifiée requise.",
        403,
    )
    limit(f"cost-ledger:{s.owner_id}", 60, 60)
    q = r.query_params
    stamp = now()
    if r.method == "POST":
        require(not q)
        month = d.get("month")
    else:
        require(
            not d
            and set(q) <= {"month", "page", "export"}
            and all(len(q.getlist(k)) == 1 for k in q)
        )
        month = q.get("month", stamp.strftime("%Y-%m"))
    raw = q.get("page", "1")
    export = q.get("export", "")
    require(
        re.fullmatch("[1-9][0-9]{0,5}", raw)
        and export in ("", "csv")
        and not (export and "page" in q)
    )
    start, end = period(month)
    today = stamp.date()
    if r.method == "POST":
        _post(s.owner, d, start.date(), end.date(), today)
    rows = CostEntry.objects.filter(day__gte=start.date(), day__lt=end.date()).order_by(
        "-day", "-created", "-pk"
    )
    if export:
        limit(f"cost-csv:{s.owner_id}", 10, 60)
        data = _csv(rows)
        audit(s.owner, "Export CSV du journal de dépenses", s.owner)
        return dict(csv=data)
    if r.method == "GET":
        audit(s.owner, "Consultation du journal de dépenses", s.owner)
    totals = rows.aggregate(
        count=Count("pk"),
        **{
            kind: Sum("amount", filter=Q(kind=kind, voided=None), default=0)
            for kind in KINDS
        },
    )
    spent = sum(totals[k] for k in KINDS)
    earned = Settlement.objects.filter(
        checkout__in=verified(False).filter(booking__state="Terminée"),
        created__gte=start,
        created__lt=end,
        created__lte=stamp,
        refund__isnull=True,
    ).aggregate(total=Sum("commission", default=0))["total"]
    target = (
        BudgetTarget.objects.filter(month=start.date(), amount__gt=0)
        .values_list("amount", flat=True)
        .first()
    )
    forecast = CostProjection.objects.filter(month=start.date()).first()
    page = min(int(raw), max(1, (totals["count"] + PAGE - 1) // PAGE))
    offset = (page - 1) * PAGE
    return dict(
        month=month,
        today=today,
        page=page,
        more=totals["count"] > offset + PAGE,
        currency="XOF",
        totals=totals,
        earned=earned,
        spent=spent,
        net=earned - spent if start.date() <= today else None,
        target=target,
        planned=forecast.amount if forecast else None,
        projected=target - forecast.amount if target is not None and forecast else None,
        version=forecast.version if forecast else 0,
        items=[_view(row) for row in rows[offset : offset + PAGE]],
    )
