"""A156. Indices de double paiement sur les encaissements rapprochés de la période."""

from datetime import timedelta
import re
from uuid import NAMESPACE_URL, uuid5

from django.db import connection
from django.db.models import F, OuterRef, Subquery, Value

from .billing import _number
from .common import audit, limit, now, require
from .models import Event
from .settlements import verified
from .subscription_monitor import verified_payments

ROOT = "admin/duplicate-monitor"
ROUTES = {ROOT: "GET", ROOT + "/<uuid:id>": "POST"}
LABELS = {
    "escalated": "Double paiement potentiel • À vérifier avec le prestataire",
    "distinct": "Double paiement potentiel • Opérations distinctes",
    "open": "Double paiement potentiel • Réexamen demandé",
}
STATES = {v: k for k, v in LABELS.items()}
PAGE = 20
MAX_ROWS = 20000


def _receipts(start, stamp):
    evidence = (
        Event.objects.filter(
            resource=OuterRef("booking_id"),
            actor=None,
            recipient_id=OuterRef("booking__quote__parent_id"),
            action="Confirmé par Jèko",
        )
        .order_by("created")
        .values("created")[:1]
    )

    def rows(qs, kind, owner, scope, issued):
        return (
            qs.annotate(
                kind=Value(kind),
                account=F(owner),
                offer_scope=F(scope),
                issued=issued,
                learner_scope=F("booking__child_id") if kind == "lesson" else F(owner),
            )
            .filter(issued__gte=start, issued__lte=stamp)
            .values(
                "id",
                "request_id",
                "amount",
                "kind",
                "account",
                "offer_scope",
                "learner_scope",
                "issued",
            )
        )

    lessons = rows(
        verified(False),
        "lesson",
        "booking__quote__parent_id",
        "booking__tutor_id",
        Subquery(evidence),
    )
    plans = rows(
        verified_payments(),
        "subscription",
        "enrollment__owner_id",
        "enrollment__revision__plan_id",
        F("paid_at"),
    )
    return lessons.union(plans, all=True).order_by("issued", "kind", "id")[
        : MAX_ROWS + 1
    ]


def _entry(row):
    return dict(
        kind=row["kind"],
        issued=row["issued"],
        amount=row["amount"],
        number=_number(row["kind"], row["id"]),
    )


def signals(days, stamp):
    """Une même demande Jèko entre registres ou deux confirmations rapprochées."""
    by_request = {}
    previous = {}
    cases = {}
    for i, row in enumerate(
        _receipts(stamp - timedelta(days=days), stamp).iterator(chunk_size=500)
    ):
        require(i < MAX_ROWS, "Volume trop élevé. Réduisez la période.")
        key = (
            row["kind"],
            row["account"],
            row["offer_scope"],
            row["learner_scope"],
            row["amount"],
        )
        other = by_request.get(row["request_id"])
        earlier = previous.get(key)
        if earlier and row["issued"] - earlier["issued"] > timedelta(minutes=10):
            earlier = None
        for reason, first in (("reference", other), ("close", earlier)):
            if first is None:
                continue
            pair = [_entry(first), _entry(row)]
            # La qualification est invalidée si une preuve, l'heure ou le montant change.
            identity = [reason]
            for entry in (first, row):
                identity.extend(
                    (
                        entry["kind"],
                        str(entry["id"]),
                        str(entry["request_id"]),
                        entry["issued"].isoformat(),
                        str(entry["amount"]),
                        str(entry["account"]),
                        str(entry["offer_scope"]),
                        str(entry["learner_scope"]),
                    )
                )
            case = uuid5(NAMESPACE_URL, "minprof/duplicate/" + "/".join(identity))
            cases[case] = dict(
                id=case, reason=reason, payments=pair, status="open", version=0
            )
        by_request[row["request_id"]] = row
        previous[key] = row
    return cases


def _states(cases):
    rows = (
        Event.objects.filter(
            resource__in=cases.keys(),
            actor__isnull=False,
            action__in=STATES.keys(),
        )
        .order_by("created", "pk")
        .values_list("resource", "action")
    )
    for key, action in rows.iterator():
        cases[key]["version"] += 1
        cases[key]["status"] = STATES[action]


def _classify(s, id, d):
    require(
        set(d) == {"version", "decision", "days"}
        and type(d["days"]) is int
        and d["days"] in (7, 30, 90)
        and type(d["version"]) is int
        and d["version"] >= 0
        and d["decision"] in LABELS
    )
    # Verrou applicatif partagé entre administrateurs, détenu par la transaction HTTP.
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_advisory_xact_lock(%s)", [int(id.hex[:15], 16)])
    case = signals(d["days"], now()).get(id)
    require(case, "Le dossier a changé. Actualisez la liste.", 409)
    _states({id: case})
    if case["status"] == d["decision"] and case["version"] == d["version"] + 1:
        return dict(status=case["status"], version=case["version"])
    require(
        case["version"] == d["version"] and case["status"] != d["decision"],
        "Ce dossier a déjà été traité. Actualisez la liste.",
        409,
    )
    Event.objects.create(actor=s.owner, resource=id, action=LABELS[d["decision"]])
    return dict(status=d["decision"], version=case["version"] + 1)


def handle(r, p, id, s, d):
    require(
        s.role == "admin"
        and s.owner.roles == ["admin"]
        and s.sms_verified
        and not s.owner.fixture
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    limit(f"duplicate-monitor:{s.owner_id}", 45, 60)
    q = r.query_params
    if p != ROOT:
        require(not q)
        return _classify(s, id, d)
    require(
        not d
        and set(q) <= {"days", "page", "status"}
        and all(len(q.getlist(k)) == 1 for k in q)
    )
    days = q.get("days", "30")
    status = q.get("status", "all")
    page = q.get("page", "1")
    require(
        days in ("7", "30", "90")
        and status in ("all", *LABELS)
        and re.fullmatch("[1-9][0-9]{0,5}", page)
    )
    stamp = now()
    cases = signals(int(days), stamp)
    _states(cases)
    totals = dict.fromkeys(LABELS, 0)
    selected = []
    for case in reversed(cases.values()):
        totals[case["status"]] += 1
        if status in ("all", case["status"]):
            selected.append(case)
    page = min(int(page), max(1, (len(selected) + PAGE - 1) // PAGE))
    offset = (page - 1) * PAGE
    audit(s.owner, "Consultation des doubles paiements potentiels", s.owner)
    return dict(
        updated=stamp,
        days=int(days),
        page=page,
        more=len(selected) > offset + PAGE,
        totals=totals,
        items=selected[offset : offset + PAGE],
    )
