"""Campagnes à la demande. Aucun accès aux coordonnées ou à la position GPS."""

from datetime import timedelta
import re

from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q

from .campaign_models import Campaign, CampaignPreference, CampaignRead
from .common import audit, date, limit, now, one, require
from .gazetteer import catalog
from .models import Account, Consent
from .public_text import clean_public

ROUTES = {
    "admin/campaigns": "GET POST",
    "admin/campaigns/<uuid:id>": "POST",
    "campaigns": "GET POST",
    "campaigns/<uuid:id>": "POST",
}
TOPICS = ("newsletter", "announcement")


def city_name(identifier):
    if identifier is None:
        return ""
    return catalog()[0].get(identifier, {}).get("name", "Ville indisponible")


def validate_city(identifier):
    if identifier is not None:
        require(
            type(identifier) is int
            and catalog()[0].get(identifier, {}).get("kind") == "ville",
            "Choisissez une ville du répertoire.",
        )


def describe(row, admin, clock):
    data = dict(
        id=row.pk, title=row.title, category=row.category, start=row.start, end=row.end
    )
    if admin:
        state = (
            "cancelled"
            if row.cancelled
            else (
                "template"
                if not row.start
                else (
                    "scheduled"
                    if row.start > clock
                    else "ended" if row.end <= clock else "active"
                )
            )
        )
        data.update(
            body=row.body,
            city=row.city,
            city_name=city_name(row.city),
            audience=row.audience,
            state=state,
            opened=row.opened,
        )
    else:
        data["opened"] = row.opened
    return data


def listing(r, rows, admin, clock):
    params = r.query_params
    require(set(params) <= {"page"} and len(params.getlist("page")) <= 1)
    page = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,5}", page))
    offset = (int(page) - 1) * 12
    batch = list(rows.order_by("-start", "-created", "id")[offset : offset + 13])
    return dict(
        items=[describe(row, admin, clock) for row in batch[:12]], more=len(batch) > 12
    )


def manage(r, rows, id, owner, d, clock):
    if r.method == "GET":
        return listing(r, rows.annotate(opened=Count("campaignread")), True, clock)
    limit("campaigns:" + str(owner.pk), 60, 600)
    if id:
        require(d == {"action": "cancel"})
        row = one(rows.select_for_update(), pk=id)
        require(
            not row.cancelled and (not row.end or row.end > clock),
            "La diffusion est déjà terminée.",
            409,
        )
        row.cancelled = True
        row.save(update_fields=["cancelled"])
        audit(owner, "Retrait campagne", row)
        return {"id": row.pk}
    require(set(d) == {"title", "body", "audience", "city", "category", "start", "end"})
    require(d["audience"] in ("all", "parent", "teacher") and d["category"] in TOPICS)
    validate_city(d["city"])
    start = end = None
    if d["end"] is not None:
        start = date(d["start"]) if d["start"] is not None else clock
        end = date(d["end"])
        require(
            clock - timedelta(minutes=1) <= start < end
            and end > clock
            and end - start <= timedelta(days=366),
            "Vérifiez les dates de diffusion. Durée maximale de 366 jours.",
        )
    else:
        require(d["start"] is None)
    row = Campaign.objects.create(
        fixture=owner.fixture,
        title=clean_public(d["title"], 100),
        body=clean_public(d["body"], 3000),
        audience=d["audience"],
        category=d["category"],
        city=d["city"],
        start=start,
        end=end,
    )
    audit(owner, "Programmation campagne" if start else "Modèle campagne", row)
    return {"id": row.pk}


def preferences(owner, d):
    event = (
        owner.consent_set.filter(purpose="marketing")
        .order_by("-created", "-pk")
        .first()
    )
    version = str(event.pk) if event else None
    pref = CampaignPreference.objects.filter(owner=owner).first() or CampaignPreference(
        owner=owner
    )
    if d is not None:
        require(set(d) == {"city", "version", *TOPICS})
        require(all(type(d[key]) is bool for key in TOPICS))
        validate_city(d["city"])
        enabled = any(d[key] for key in TOPICS)
        require(
            not enabled or version == d["version"],
            "Vos préférences ont changé. Actualisez la page.",
            409,
        )
        pref.city = d["city"] if enabled else None
        pref.newsletter, pref.announcement = d["newsletter"], d["announcement"]
        pref.save()
        event = Consent.objects.create(
            owner=owner, purpose="marketing", granted=enabled
        )
        version = str(event.pk)
    granted = bool(event and event.granted)
    city = pref.city if granted else None
    return dict(
        version=version,
        city=city,
        city_name=city_name(city),
        granted=granted,
        **{topic: granted and getattr(pref, topic) for topic in TOPICS}
    )


@transaction.atomic
def handle(r, p, id, s, d):
    owner = s.owner
    rows = Campaign.objects.filter(fixture=owner.fixture)
    if p.startswith("admin/"):
        require(
            s.role == "admin" and owner.roles == ["admin"],
            "Administration requise.",
            403,
        )
        return manage(r, rows, id, owner, d, now())
    require(s.role in ("teacher", "parent"), "Accès refusé.", 403)
    if r.method == "POST":
        owner = one(Account.objects.select_for_update(), pk=owner.pk, active=True)
        limit("campaign-preferences:" + str(owner.pk), 90, 60)
    pref = preferences(owner, d if not id and r.method == "POST" else None)
    clock = now()
    rows = rows.filter(
        Q(city__isnull=True) | Q(city=pref["city"]),
        cancelled=False,
        start__lte=clock,
        end__gt=clock,
        audience__in=("all", s.role),
        category__in=[key for key in TOPICS if pref[key]],
    )
    if id:
        require(d == {"action": "open"})
        row = one(rows.select_for_update(), pk=id)
        CampaignRead.objects.get_or_create(owner=owner, campaign=row)
        return {"body": row.body}
    opened = CampaignRead.objects.filter(owner=owner, campaign_id=OuterRef("pk"))
    return dict(
        preferences=pref,
        **listing(r, rows.annotate(opened=Exists(opened)), False, clock)
    )
