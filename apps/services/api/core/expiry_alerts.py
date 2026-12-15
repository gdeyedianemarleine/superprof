"""Rappels de service dans la boîte du parent, sans envoi externe."""

from datetime import timedelta
from zoneinfo import ZoneInfo

from django.db import transaction
from django.db.models import Exists, OuterRef, Q

from .common import audit, now
from .models import Account, Enrollment, Event
from .renewal import _eligible

EARLY = "Abonnement • Échéance proche"
LAST = "Abonnement • Dernières 24 h"
DAY = timedelta(days=1)
BATCH_SIZE = 100


def _candidates(stamp):
    alerts = Event.objects.filter(
        resource=OuterRef("pk"), recipient_id=OuterRef("owner_id"), actor=None
    )
    return Enrollment.objects.filter(
        Q(expires__gt=stamp + DAY) & ~Exists(alerts.filter(action__startswith=EARLY))
        | Q(expires__lte=stamp + DAY) & ~Exists(alerts.filter(action__startswith=LAST)),
        owner__active=True,
        owner__roles__contains=["parent"],
        owner__fixture=False,
        cancelled=None,
        mode__in=["free", "trial", "paid"],
        expires__gt=stamp,
        expires__lte=stamp + 3 * DAY,
    ).order_by("pk")


@transaction.atomic
def _notify(pk, owner_id):
    owner = (
        Account.objects.select_for_update(skip_locked=True, no_key=True)
        .filter(pk=owner_id, active=True, roles__contains=["parent"], fixture=False)
        .first()
    )
    if not owner:
        return "skipped"
    entry = (
        Enrollment.objects.select_for_update(skip_locked=True, of=("self",))
        .select_related("revision")
        .filter(pk=pk, owner=owner, cancelled=None)
        .first()
    )
    if not entry:
        return "skipped"
    stamp = now()
    if not stamp < entry.expires <= stamp + 3 * DAY:
        return "skipped"
    if entry.mode == "trial":
        if entry.quote or not entry.revision.terms.get("trial"):
            return "skipped"
    elif not _eligible(entry):
        return "skipped"
    # Relire sous verrou, même si le lot a été chargé par deux workers.
    label = LAST if entry.expires <= stamp + DAY else EARLY
    if Event.objects.filter(
        resource=pk, recipient=owner, actor=None, action__startswith=label
    ).exists():
        return "skipped"
    expiry = entry.expires.astimezone(ZoneInfo("Africa/Abidjan"))
    kind = "Votre essai" if entry.mode == "trial" else "Votre formule"
    audit(
        None,
        f"{label}. {kind} arrive à échéance le {expiry:%d/%m/%Y à %H:%M} "
        "(Abidjan). Consultez vos formules.",
        entry,
        owner,
    )
    return "sent"


def process_alerts():
    """Rattraper uniquement la fenêtre en cours, sans doublon ni rappel périmé."""
    summary = dict(processed=0, sent=0, skipped=0, failed=0)
    due = _candidates(now())
    cursor = None
    while True:
        page = due if cursor is None else due.filter(pk__gt=cursor)
        rows = list(page.values_list("pk", "owner_id")[:BATCH_SIZE])
        for cursor, owner_id in rows:
            summary["processed"] += 1
            try:
                outcome = _notify(cursor, owner_id)
            except Exception:
                summary["failed"] += 1
            else:
                summary[outcome] += 1
        if len(rows) < BATCH_SIZE:
            return summary
