"""Supervision des tickets sans accès aux échanges ni aux identités des familles."""

import re
from datetime import timedelta
from uuid import UUID

from django.db import transaction
from django.db.models import Count, F, Q

from .common import audit, digest, limit, now, one, require
from .lessons import REVIEW
from .models import Account, Ticket
from .ticket_assignment import staff

ROOT = "admin/support-monitor"
STAFF = ROOT + "/<uuid:id>/agents"
ASSIGN = ROOT + "/<uuid:id>/reassign"
ROUTES = {ROOT: "GET", STAFF: "GET", ASSIGN: "POST"}
PAGE_SIZE = 15
REASONS = {
    "load": "Répartition de la charge",
    "handoff": "Relève",
    "priority": "Priorité",
    "conflict": "Conflit d’intérêts",
}
FILTERS = ("active", "priority", "waiting", "old", "closed")


def scoped():
    return Ticket.objects.filter(
        author__fixture=False,
        booking__tutor__fixture=False,
        booking__quote__parent__fixture=False,
    )


def candidates(ticket):
    excluded = [
        ticket.author_id,
        ticket.booking.tutor_id,
        ticket.booking.quote.parent_id,
    ]
    if ticket.agent_id:
        excluded.append(ticket.agent_id)
    return staff(False).exclude(pk__in=excluded)


def summary(params):
    stamp = now()
    queue = params.get("queue", "active")
    require(queue in FILTERS)
    rows = scoped().annotate(
        priority=Q(booking__state=REVIEW),
        available=(
            Q(agent__in=staff(False))
            & ~Q(agent_id=F("author_id"))
            & ~Q(agent_id=F("booking__tutor_id"))
            & ~Q(agent_id=F("booking__quote__parent_id"))
            & Q(agent__isnull=False)
        ),
    )
    active = ~Q(state="Clôturé")
    filters = dict(
        active=active,
        priority=active & Q(booking__state=REVIEW),
        waiting=active & Q(available=False),
        old=active & Q(created__lte=stamp - timedelta(days=1)),
        closed=~active,
    )
    counts = rows.aggregate(
        **{"n_" + key: Count("pk", filter=query) for key, query in filters.items()}
    )
    counts = {key: counts["n_" + key] for key in filters}
    items = rows.filter(filters[queue]).order_by("-priority", "created", "pk")
    if queue == "closed":
        items = items.order_by("-created", "-pk")
    page, pages, part = paginate(items, counts[queue], params)
    tickets = []
    for row in part.values(
        "id", "version", "created", "priority", "state", "kind", "available", "agent_id"
    ):
        # Les références d’affichage des agents ne contiennent pas leur UUID.
        code = agent_code(row["agent_id"]) if row.pop("available") else ""
        row.pop("agent_id")
        row["kind"] = "Absence" if row["kind"] == "absence" else "Dossier"
        tickets.append(dict(row, agent=code))
    return dict(asOf=stamp, counts=counts, page=page, pages=pages, items=tickets)


def agent_code(pk):
    return digest("support:" + str(pk))[:10].upper()


def paginate(rows, total, params):
    raw = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,7}", raw))
    pages = max(1, (total + PAGE_SIZE - 1) // PAGE_SIZE)
    page = min(pages, int(raw))
    offset = (page - 1) * PAGE_SIZE
    return page, pages, rows[offset : offset + PAGE_SIZE]


def list_agents(ticket, params):
    pool = (
        candidates(ticket)
        .annotate(
            workload=Count(
                "ticket",
                filter=(
                    Q(
                        ticket__author__fixture=False,
                        ticket__booking__tutor__fixture=False,
                        ticket__booking__quote__parent__fixture=False,
                    )
                    & ~Q(ticket__state="Clôturé")
                ),
            )
        )
        .order_by("workload", "pk")
    )
    page, pages, rows = paginate(pool, pool.count(), params)
    return dict(
        page=page,
        pages=pages,
        version=ticket.version,
        items=[
            dict(id=pk, code=agent_code(pk), workload=amount)
            for pk, amount in rows.values_list("pk", "workload")
        ],
    )


@transaction.atomic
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
    limit(f"support-monitor:{s.owner_id}", 100, 60)
    params = r.query_params
    keys = {ROOT: {"queue", "page"}, STAFF: {"page"}, ASSIGN: set()}[p]
    require(set(params) <= keys and all(len(params.getlist(k)) == 1 for k in params))
    require(p == ASSIGN or not d)
    if p == ROOT:
        return summary(params)
    rows = scoped().select_related("booking__quote")
    if p == ASSIGN:
        rows = rows.select_for_update(of=("self",))
    ticket = one(rows, pk=id)
    require(ticket.state != "Clôturé", "Ce dossier est clôturé.", 409)
    if p == STAFF:
        result = list_agents(ticket, params)
        audit(s.owner, "Consultation de la disponibilité de l’assistance", ticket)
        return result
    require(
        set(d) == {"version", "agent", "reason"}
        and type(d["version"]) is int
        and d["version"] > 0
        and isinstance(d["agent"], str)
        and d["reason"] in REASONS
    )
    require(ticket.version == d["version"], "Dossier modifié. Actualisez.", 409)
    # Même verrou que la modification des permissions, puis relecture des droits.
    pk = UUID(d["agent"])
    agent = one(Account.objects.select_for_update(), pk=pk, fixture=False)
    require(
        candidates(ticket).filter(pk=pk).exists(),
        "Agent indisponible ou déjà affecté. Actualisez.",
        409,
    )
    ticket.agent = agent
    ticket.version += 1
    ticket.save(update_fields=["agent", "version"])
    audit(s.owner, "Affectation assistance · " + REASONS[d["reason"]], ticket, agent)
    return dict(version=ticket.version)
