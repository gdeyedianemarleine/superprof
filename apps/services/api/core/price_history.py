"""R050. Les aperçus et les devis n'écrivent aucune révision."""

import re
from django.db.models import Q
from .common import require
from .models import Offer
from .price_models import PriceRevision

ROUTES = {"me/price-history": "GET"}
TERMS = ("hourly", "travel", "radius", "durations", "active")


def previous(offer):
    # validated_offer(write=True) détient déjà le verrou de cette offre.
    if offer._state.adding:
        return None
    return Offer.objects.values(*TERMS).get(pk=offer.pk)


def record(offer, before):
    after = {field: getattr(offer, field) for field in TERMS}
    if before is None:
        kind = "created"
    elif before["active"] != after["active"]:
        kind = "resumed" if after["active"] else "paused"
    else:
        kind = "edited"
    PriceRevision.objects.create(
        offer=offer,
        version=offer.version,
        grade=offer.grade,
        area=offer.area,
        subject=offer.subject.title,
        kind=kind,
        before=before,
        after=after,
    )


def handle(r, p, id, s, d):
    require(s.role == "teacher", "Réservé au répétiteur.", 403)
    params = r.query_params
    require(
        not d
        and set(params) <= {"page", "kind", "q"}
        and all(len(params.getlist(k)) == 1 for k in params)
    )
    page = params.get("page", "1")
    require(re.fullmatch("[1-9][0-9]{0,5}", page))
    rows = PriceRevision.objects.filter(offer__tutor=s.owner)
    if "kind" in params:
        require(params["kind"] in ("created", "edited", "paused", "resumed"))
        rows = rows.filter(kind=params["kind"])
    if "q" in params:
        term = params["q"].strip()
        require(1 <= len(term) <= 80 and term.isprintable())
        rows = rows.filter(
            Q(subject__icontains=term)
            | Q(grade__icontains=term)
            | Q(area__icontains=term)
        )
    start = (int(page) - 1) * 15
    items = list(
        rows.order_by("-created", "-pk").values(
            "offer",
            "version",
            "created",
            "subject",
            "grade",
            "area",
            "kind",
            "before",
            "after",
        )[start : start + 16]
    )
    return dict(items=items[:15], more=len(items) > 15)
