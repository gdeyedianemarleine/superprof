"""Désabonnement immédiat sur demande privée et contrôle administratif facultatif."""

from uuid import UUID

from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q, Subquery

from .campaign_models import CampaignPreference
from .campaigns import preferences
from .common import audit, limit, one, require
from .models import Account, Consent, Event

ADMIN = "admin/marketing-optouts"
REQUEST = "me/marketing-optout-request"
ROUTES = {ADMIN: "GET POST", REQUEST: "POST"}
ASK = "Demande de contrôle du désabonnement commercial"
DONE = "Désabonnement commercial vérifié"


def latest(owner_id):
    return Consent.objects.filter(owner_id=owner_id, purpose="marketing").order_by(
        "-created", "-pk"
    )


def pending():
    # Un nouveau choix du client rend la demande précédente caduque.
    done = Event.objects.filter(action=DONE, resource=OuterRef("pk"))
    return Event.objects.filter(
        ~Exists(done),
        action=ASK,
        actor__fixture=False,
        resource=Subquery(latest(OuterRef("actor_id")).values("pk")[:1]),
    ).order_by("created", "pk")


def summary():
    active = (
        CampaignPreference.objects.filter(
            owner__fixture=False,
            owner__active=True,
            owner__roles__contained_by=["parent", "teacher"],
        )
        .filter(Q(owner__roles__contains=["parent"]) | Q(owner__roles__contains=["teacher"]))
        .annotate(granted=Subquery(latest(OuterRef("owner_id")).values("granted")[:1]))
        .filter(granted=True)
    )
    totals = active.aggregate(
        subscribed=Count("pk", filter=Q(newsletter=True) | Q(announcement=True)),
        newsletter=Count("pk", filter=Q(newsletter=True)),
        announcement=Count("pk", filter=Q(announcement=True)),
    )
    rows = pending()
    return dict(
        **totals, pending=rows.count(), items=list(rows.values("id", "created")[:20])
    )


@transaction.atomic
def handle(r, p, id, s, d):
    require(not r.query_params)
    actor = s.owner
    require(not actor.fixture and s.sms_verified, "Compte vérifié requis.", 403)
    if p == REQUEST:
        require(s.role in ("parent", "teacher"), "Espace client requis.", 403)
        require(set(d) == {"version"} and type(d["version"]) is str)
        limit(f"optout:{actor.pk}", 10, 600)
        actor = one(Account.objects.select_for_update(), pk=actor.pk, active=True)
        event = latest(actor.pk).first()
        require(
            event and event.granted and str(event.pk) == d["version"],
            "Préférences modifiées. Actualisez la page.",
            409,
        )
        # Suspension immédiate, sans attendre le passage de l’administration.
        preferences(
            actor,
            dict(city=None, newsletter=False, announcement=False, version=d["version"]),
        )
        audit(actor, ASK, latest(actor.pk).first())
        return {"granted": False}
    require(
        s.role == "admin"
        and actor.roles == ["admin"]
        and r.headers.get("X-Mobile") != "1",
        "Administration Web requise.",
        403,
    )
    limit(f"admin-optout:{actor.pk}", 90, 60)
    if r.method == "GET":
        require(not d)
        return summary()
    require(set(d) == {"request"} and isinstance(d["request"], str))
    try:
        key = UUID(d["request"])
    except ValueError:
        require(False)
    event = one(pending(), pk=key)
    owner = one(Account.objects.select_for_update(), pk=event.actor_id, fixture=False)
    require(pending().filter(pk=key).exists(), "La demande a changé.", 409)
    # Interdit de retirer un consentement actif, y compris renouvelé depuis la demande.
    choice = latest(owner.pk).first()
    require(
        choice and choice.pk == event.resource and not choice.granted,
        "Les préférences ont changé.",
        409,
    )
    CampaignPreference.objects.filter(owner=owner).delete()
    audit(actor, DONE, event, owner)
    return {"handled": True}
