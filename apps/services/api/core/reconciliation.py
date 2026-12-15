"""F53. Comparaison éphémère d'un relevé de paiements Jèko réussis, en XOF."""

import csv
import re
from collections import Counter
from datetime import date, datetime, time, timedelta
from io import StringIO

from django.conf import settings
from django.db.models import BigIntegerField, Exists, OuterRef
from django.db.models.functions import Cast
from django.utils import timezone

from .common import Failure, limit, require
from .jeko import METHODS
from .models import Checkout, Event

ROUTES = {"admin/reconciliation": "POST"}
MAX_ROWS = 2000
MAX_BYTES = 256000
HEADER = ["reference", "amount", "currency"]
# La requête Jèko contient l'UUID du Checkout. Le justificatif l'affiche
# sans tirets, en majuscules et préfixé de MP-.
REFERENCE = re.compile(
    r"MP-[0-9a-f]{32}|[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}",
    re.IGNORECASE | re.ASCII,
)


def period(data):
    try:
        start, end = (date.fromisoformat(data[k]) for k in ("start", "end"))
    except (TypeError, ValueError):
        raise Failure("Dates attendues au format AAAA-MM-JJ.", 422) from None
    require(
        start.isoformat() == data["start"]
        and end.isoformat() == data["end"]
        and start <= end < date.max
        and (end - start).days < 31,
        "Choisissez une période de 1 à 31 jours inclus.",
    )
    zone = timezone.get_default_timezone()
    return (
        datetime.combine(start, time.min, tzinfo=zone),
        datetime.combine(end + timedelta(days=1), time.min, tzinfo=zone),
    )


def statement(value):
    require(isinstance(value, str), "Relevé CSV attendu.")
    try:
        size = len(value.encode("utf-8"))
    except UnicodeError:
        raise Failure("Encodage UTF-8 attendu.", 422) from None
    require(size <= MAX_BYTES, "Relevé limité à 256 000 octets.")
    reader = csv.reader(StringIO(value.removeprefix("\ufeff"), newline=""), strict=True)
    records = []
    try:
        require(
            next(reader, None) == HEADER, "En-tête attendu : reference,amount,currency"
        )
        for fields in reader:
            require(len(records) < MAX_ROWS, "Relevé limité à 2 000 paiements.")
            line = reader.line_num
            require(len(fields) == 3, f"Ligne {line} · trois colonnes attendues.")
            raw, amount, currency = fields
            require(
                not raw or REFERENCE.fullmatch(raw),
                f"Ligne {line} · référence MINPROF invalide.",
            )
            require(currency == "XOF", f"Ligne {line} · devise XOF attendue.")
            require(
                re.fullmatch(r"[1-9][0-9]{0,8}", amount),
                f"Ligne {line} · montant entier de 1 à 999 999 999 attendu.",
            )
            ref = (
                "MP-" + raw.upper().removeprefix("MP-").replace("-", "") if raw else ""
            )
            records.append((line, ref, int(amount)))
    except csv.Error:
        raise Failure(f"Ligne {reader.line_num} · format CSV invalide.", 422) from None
    return records


def payments(fixture, start, stop):
    confirmed = Event.objects.filter(
        resource=OuterRef("booking_id"),
        actor__isnull=True,
        recipient_id=OuterRef("booking__quote__parent_id"),
        action="Confirmé par Jèko",
        created__gte=start,
        created__lt=stop,
    )
    # Même preuve de confirmation que le justificatif. Un litige ultérieur
    # ne fait pas disparaître le règlement déjà reçu du rapprochement.
    rows = (
        Checkout.objects.filter(
            Exists(confirmed),
            booking__quote__parent__fixture=fixture,
            booking__tutor__fixture=fixture,
            booking__payment="Confirmé par Jèko",
            state="success",
            request_id__isnull=False,
            method__in=METHODS,
            amount__gt=0,
            amount=Cast("booking__quote__price__total", BigIntegerField()),
        )
        .order_by("pk")
        .values_list("pk", "amount")[: MAX_ROWS + 1]
    )
    require(
        len(rows) <= MAX_ROWS, "Plus de 2 000 paiements confirmés. Réduisez la période."
    )
    return {"MP-" + identifier.hex.upper(): amount for identifier, amount in rows}


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and s.owner.active
        and (not settings.EXTERNAL if s.owner.fixture else s.sms_verified),
        "Administration interdite.",
        403,
    )
    limit(f"reconciliation:{s.owner_id}", 30, 60)
    require(not r.query_params and set(d) == {"csv", "start", "end"})
    first, stop = period(d)
    records = statement(d["csv"])
    verified = payments(s.owner.fixture, first, stop)
    counts = Counter(ref for _, ref, _ in records)
    matched = 0
    items = []
    for line, ref, received in records:
        expected = verified.get(ref)
        if not ref:
            issue = "missing_reference"
        elif counts[ref] > 1:
            # Aucun exemplaire d'un doublon n'est rapproché automatiquement.
            issue = "duplicate"
        elif expected is None:
            issue = "missing_local"
        elif received != expected:
            issue = "amount_mismatch"
        else:
            matched += 1
            continue
        items.append(
            dict(
                reference=ref,
                issue=issue,
                expected=expected,
                received=received,
                line=line,
            )
        )
    for ref, amount in verified.items():
        if ref not in counts:
            items.append(
                dict(
                    reference=ref,
                    issue="missing_statement",
                    expected=amount,
                    received=None,
                    line=None,
                )
            )
    return dict(
        start=d["start"],
        end=d["end"],
        fixture=s.owner.fixture,
        currency="XOF",
        rows=len(records),
        verified=len(verified),
        matched=matched,
        items=items,
    )
