"""Signalement privé distinct d’une contestation de paiement ou du blocage de contact."""

import re

from cryptography.fernet import InvalidToken
from django.core.paginator import Paginator
from django.db import transaction
from django.db.models import BooleanField, Case, Q, Value, When

from .common import audit, clean, limit, one, open_box, require, seal
from .incident_models import SafetyIncident
from .lessons import visible
from .models import Account, Event
from .public_text import display_public

MINE = "me/incidents"
COURSES = MINE + "/courses"
ADMIN = "admin/incidents"
ACTION = ADMIN + "/<uuid:id>/action"
ROUTES = {MINE: "GET POST", COURSES: "GET", ADMIN: "GET", ACTION: "POST"}
CATEGORIES = ("minor", "safety", "conduct")
OPERATIONS = {
    "claim": "Prise en charge d’un signalement",
    "read": "Consultation confidentielle d’un incident",
    "refer": "Transmission interne d’un incident prioritaire",
    "warn": "Avertissement de conduite",
    "resolve": "Clôture après examen du signalement",
    "dismiss": "Clôture sans suite du signalement",
}
WARNING = "Avertissement MINPROF · Respectez les règles de conduite et de sécurité. Contactez l’assistance pour toute question."


def escalation(row):
    # Le message ne révèle ni le motif, ni le nom d’une famille.
    for actor in (
        Account.objects.filter(active=True, roles=["admin"], fixture=False)
        .exclude(
            pk__in=[row.author_id, row.booking.tutor_id, row.booking.quote.parent_id]
        )
        .iterator()
    ):
        audit(None, "Signalement prioritaire à examiner", row, actor)


def items(s, admin):
    rows = SafetyIncident.objects.filter(
        author__fixture=False,
        booking__tutor__fixture=False,
        booking__quote__parent__fixture=False,
    ).select_related("assigned", "booking__quote")
    if admin:
        return rows.exclude(
            Q(author=s.owner)
            | Q(booking__tutor=s.owner)
            | Q(booking__quote__parent=s.owner)
        )
    return rows.filter(author=s.owner, booking__in=visible(s))


def eligible(agent):
    return bool(
        agent and agent.active and agent.roles == ["admin"] and not agent.fixture
    )


def summary(row, actor, admin):
    mine = admin and actor.pk == row.assigned_id and eligible(actor)
    result = dict(
        id=row.pk,
        created=row.created,
        version=row.version,
        category=row.category,
        state=row.state,
        course=row.booking.start,
    )
    if admin:
        result.update(
            mine=mine,
            claimable=row.state != "closed" and not eligible(row.assigned),
            mayWarn=mine
            and row.state == "active"
            and not row.warned
            and row.author_id == row.booking.quote.parent_id,
            warned=row.warned,
        )
    return result


def listing(s, params, admin, courses):
    keys = {"page", "queue"} if admin else {"page"}
    require(set(params) <= keys and all(len(params.getlist(k)) == 1 for k in params))
    page = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,6}", page))
    if courses:
        rows = (
            visible(s).select_related("quote__offer__subject").order_by("-start", "pk")
        )
    else:
        rows = items(s, admin)
        if admin:
            queue = params.get("queue", "open")
            require(queue in ("open", "closed"))
            rows = (
                rows.filter(state="closed")
                if queue == "closed"
                else rows.exclude(state="closed")
            )
            rows = rows.annotate(
                urgent=Case(
                    When(Q(state="urgent") | Q(category="minor"), then=Value(True)),
                    default=Value(False),
                    output_field=BooleanField(),
                )
            ).order_by("-urgent", "created", "pk")
        else:
            rows = rows.order_by("-created", "pk")
    part = Paginator(rows, 15).get_page(int(page))
    if courses:
        data = [
            dict(
                id=row.pk,
                start=row.start,
                subject=display_public(row.quote.offer.subject.title),
            )
            for row in part.object_list
        ]
    else:
        data = [summary(row, s.owner, admin) for row in part.object_list]
    return dict(page=part.number, pages=part.paginator.num_pages, items=data)


def report(s, d):
    require(
        set(d) == {"booking", "category", "detail"}
        and d["category"] in CATEGORIES
        and isinstance(d["booking"], str)
    )
    text = clean(d["detail"], 1800)
    require(all(c.isprintable() or c in "\n\r\t" for c in text))
    booking = one(visible(s).select_for_update(of=("self",)), pk=d["booking"])
    require(
        not SafetyIncident.objects.filter(
            booking=booking, author=s.owner, category=d["category"]
        )
        .exclude(state="closed")
        .exists(),
        "Un dossier de cette catégorie est déjà en cours pour ce cours.",
        409,
    )
    row = SafetyIncident.objects.create(
        booking=booking,
        author=s.owner,
        category=d["category"],
        state="urgent" if d["category"] in ("minor", "safety") else "open",
        encrypted=seal(
            dict(detail=text, author=str(s.owner_id), booking=str(booking.pk))
        ),
    )
    # Ne jamais utiliser le cours comme ressource du journal partagé.
    audit(s.owner, "Signalement enregistré", row, s.owner)
    if row.state == "urgent":
        escalation(row)
    return summary(row, s.owner, False)


def operate(s, id, d):
    require(
        set(d) == {"version", "action"}
        and type(d["version"]) is int
        and d["action"] in OPERATIONS
    )
    action = d["action"]
    row = one(items(s, True).select_for_update(of=("self",)), pk=id)
    require(
        row.version == d["version"] and row.state != "closed",
        "Dossier modifié ou fermé.",
        409,
    )
    if action == "claim":
        require(not eligible(row.assigned), "Dossier déjà pris en charge.", 409)
        row.assigned = s.owner
        row.state = "active"
    else:
        require(
            row.assigned_id == s.owner_id and row.state == "active",
            "Dossier non attribué.",
            403,
        )
        if action == "read":
            try:
                box = open_box(row.encrypted)
            except InvalidToken:
                require(False, "Intégrité du signalement à contrôler.", 409)
            require(
                box["author"] == str(row.author_id)
                and box["booking"] == str(row.booking_id),
                "Intégrité du signalement à contrôler.",
                409,
            )
            audit(s.owner, OPERATIONS[action], row)
            return dict(version=row.version, detail=box["detail"])
        if action in ("warn", "resolve", "dismiss"):
            # Une transmission suivie d'une reprise par le même agent exige
            # une nouvelle lecture. Sans trace de prise en charge, refuser.
            history = Event.objects.filter(actor=s.owner, resource=row.pk)
            last_claim = (
                history.filter(action=OPERATIONS["claim"])
                .order_by("-created")
                .values("created")[:1]
            )
            require(
                history.filter(
                    action=OPERATIONS["read"], created__gt=last_claim
                ).exists(),
                "Consultez le signalement depuis sa dernière prise en charge.",
                409,
            )
        if action == "warn":
            require(
                not row.warned and row.author_id == row.booking.quote.parent_id,
                "Avertissement indisponible.",
                409,
            )
            row.warned = True
            # L’avertissement ne doit pas fournir le numéro du dossier confidentiel.
            audit(s.owner, WARNING, row.booking.tutor, row.booking.tutor)
        elif action == "refer":
            row.state = "urgent"
            row.assigned = None
            escalation(row)
        else:
            row.state = "closed"
            audit(None, "Traitement du signalement terminé", row, row.author)
    row.version += 1
    row.save()
    audit(s.owner, OPERATIONS[action], row)
    return dict(version=row.version, detail="")


@transaction.atomic
def handle(r, p, id, s, d):
    admin = p in (ADMIN, ACTION)
    require(
        s.sms_verified
        and not s.owner.fixture
        and (
            (
                admin
                and s.role == "admin"
                and s.owner.roles == ["admin"]
                and r.headers.get("X-Mobile") != "1"
            )
            or (
                not admin
                and s.role in ("parent", "teacher")
                and set(s.owner.roles) <= {"teacher", "parent"}
            )
        ),
        "Accès interdit.",
        403,
    )
    limit(f"incidents:{s.owner_id}", 90, 60)
    if r.method == "GET":
        require(not d)
        return listing(s, r.query_params, admin, p == COURSES)
    require(not r.query_params)
    return operate(s, id, d) if admin else report(s, d)
