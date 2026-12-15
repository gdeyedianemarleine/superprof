"""Formules versionnées. Aucun devis ne constitue une preuve de paiement."""

import re
from datetime import timedelta
from secrets import compare_digest
from django.db.models import Count, F, Q
from .common import audit, limit, now, one, open_box, require, seal
from .models import Account, Enrollment, Plan, PlanRevision
from . import jeko, sms
from .public_text import clean_public

ADMIN = "admin/plans"
MINE = "me/plans"
ROUTES = {
    ADMIN: "GET POST",
    ADMIN + "/<uuid:id>": "PUT",
    MINE: "GET POST",
    MINE + "/<uuid:id>/cancel": "POST",
}
BOUNDS = {
    "price": (0, 10**9),
    "days": (1, 366),
    "trial": (0, 90),
    "discount": (0, 99),
    "hours": (0, 1000),
    "children": (1, 50),
}


def check_version(row, d):
    require(
        type(d.get("version")) is int and d["version"] == row.version,
        "Version modifiée. Actualisez.",
        409,
    )


def coupon(code):
    require(
        isinstance(code, str) and re.fullmatch("[A-Za-z0-9_-]{4,32}", code),
        "Code de réduction invalide.",
    )
    return code.upper()


def revise(actor, id, d):
    fields = {"name", "tier", "published", "sponsor", "coupon", *BOUNDS}
    require(set(d) == (fields | {"version"} if id else fields))
    require(
        type(d["published"]) is bool
        and d["tier"] in ("Gratuit", "Premium", "Professionnel")
    )
    for key, (lo, hi) in BOUNDS.items():
        require(type(d[key]) is int and lo <= d[key] <= hi)
    require(
        (d["tier"] == "Gratuit") == (d["price"] == 0),
        "Vérifiez la catégorie et le tarif.",
    )
    require(
        d["trial"] <= d["days"] and (d["price"] or not (d["trial"] or d["discount"])),
        "Essai ou réduction incompatible.",
    )
    require(isinstance(d["coupon"], str))
    require(not d["discount"] or d["coupon"] != "", "Renseignez le coupon.")
    require(d["discount"] or d["coupon"] == "", "Précisez la réduction.")
    terms = {k: d[k] for k in [*BOUNDS, "tier"]}
    terms["name"] = clean_public(d["name"], 80)
    terms["sponsor"] = clean_public(d["sponsor"], 80) if d["sponsor"] != "" else ""
    code = seal(coupon(d["coupon"])) if d["coupon"] else ""
    plan = Plan()
    if id:
        plan = one(Plan.objects.select_for_update(), pk=id)
        check_version(plan, d)
        plan.version += 1
    plan.published = d["published"]
    plan.save()
    rev = PlanRevision.objects.create(
        plan=plan, version=plan.version, terms=terms, coupon=code
    )
    audit(actor, "Formule enregistrée", rev)
    return dict(id=plan.pk, version=plan.version)


def subscribe(owner, d):
    require(
        set(d) == {"plan", "version", "mode", "coupon"} and isinstance(d["plan"], str)
    )
    plan = one(Plan.objects.select_for_update(), pk=d["plan"], published=True)
    check_version(plan, d)
    revision = one(PlanRevision.objects, plan=plan, version=plan.version)
    terms = revision.terms
    mode = d["mode"]
    price = terms["price"]
    duration = terms["days"]
    previous = Enrollment.objects.filter(owner=owner)
    stamp = now()
    require(
        not previous.filter(
            Q(expires__gt=stamp, cancelled=None)
            | Q(payment__state__in=["pending", "review"])
        ).exists(),
        "Annulez votre demande ou abonnement en cours avant de changer de formule.",
        409,
    )
    if mode == "trial":
        require(
            price
            and terms["trial"]
            and not previous.filter(revision__plan=plan, mode="trial").exists(),
            "Essai indisponible.",
            409,
        )
        duration = terms["trial"]
        price = 0
    elif mode == "quote":
        require(price > 0)
    else:
        require(mode == "free" and terms["tier"] == "Gratuit" and not price)
    if d["coupon"] != "":
        require(
            mode == "quote"
            and revision.coupon
            and compare_digest(coupon(d["coupon"]), open_box(revision.coupon)),
            "Code de réduction invalide.",
        )
        price -= price * terms["discount"] // 100
    item = Enrollment.objects.create(
        owner=owner,
        revision=revision,
        mode=mode,
        quote=price,
        expires=stamp + timedelta(days=duration),
    )
    audit(
        owner,
        "Devis sans paiement" if mode == "quote" else "Abonnement sans débit",
        item,
        owner,
    )
    return dict(id=item.pk, version=item.version)


def state(item, stamp):
    if item.cancelled:
        return "Annulé"
    if item.mode == "quote" and getattr(
        getattr(item, "payment", None), "state", ""
    ) in ("pending", "review"):
        return "Paiement à vérifier"
    if item.expires <= stamp:
        return "Expiré"
    if item.mode == "quote":
        return "Devis sans accès"
    if item.mode == "trial":
        return "Essai actif"
    if item.mode == "paid":
        return "Payant actif"
    return "Gratuit actif"


def listing(admin, actor, q):
    require(
        set(q) <= {"page"}
        and len(q.getlist("page")) <= 1
        and re.fullmatch("[1-9][0-9]{0,5}", q.get("page", "1"))
    )
    if not admin:
        from .renewal import process_owner

        process_owner(actor.pk)
    offset = (int(q.get("page", "1")) - 1) * 20
    rows = PlanRevision.objects.select_related("plan").filter(
        version=F("plan__version")
    )
    if not admin:
        rows = rows.filter(plan__published=True)
    rows = list(rows.order_by("-created", "-id")[offset : offset + 21])
    stamp = now()
    enrolled = Enrollment.objects.select_related("revision")
    if not admin:
        enrolled = enrolled.filter(owner=actor)
    tried = (
        set()
        if admin
        else set(
            enrolled.filter(mode="trial").values_list("revision__plan_id", flat=True)
        )
    )
    items = []
    for row in rows[:20]:
        data = dict(id=row.plan_id, version=row.version, **row.terms)
        if admin:
            data.update(
                published=row.plan.published,
                coupon=open_box(row.coupon) if row.coupon else "",
            )
        else:
            data.update(eligible=bool(row.terms["trial"] and row.plan_id not in tried))
        items.append(data)
    result = dict(items=items, more=len(rows) > 20)
    active = enrolled.filter(cancelled=None, expires__gt=stamp)
    if admin:
        result["stats"] = active.aggregate(
            free=Count("id", filter=Q(mode="free")),
            trial=Count("id", filter=Q(mode="trial")),
            quotes=Count("id", filter=Q(mode="quote")),
        )
    else:
        result["methods"] = (
            list(jeko.payment_methods())
            if jeko.configured() and sms.gateway_configured()
            else []
        )
        result["history"] = [
            dict(
                id=e.pk,
                plan=e.revision.plan_id,
                version=e.version,
                revision=e.revision.version,
                name=e.revision.terms["name"],
                state=state(e, stamp),
                expires=e.expires,
                quote=e.quote,
                days=e.revision.terms["days"],
                payment=getattr(getattr(e, "payment", None), "state", ""),
                open=e.cancelled is None
                and (
                    e.expires > stamp
                    or getattr(getattr(e, "payment", None), "state", "")
                    in ("pending", "review")
                ),
            )
            for e in enrolled.select_related("payment").order_by("-created", "-id")[:10]
        ]
    return result


def handle(r, p, id, s, d):
    admin = p.startswith("admin/")
    require(
        s.role == ("admin" if admin else "parent")
        and s.sms_verified
        and not s.owner.fixture,
        "Accès refusé.",
        403,
    )
    if r.method == "GET":
        require(not d)
        return listing(admin, s.owner, r.query_params)
    require(not r.query_params)
    limit("plans:" + str(s.owner_id), 40, 600)
    actor = one(
        Account.objects.select_for_update(),
        pk=s.owner_id,
        active=True,
        roles__contains=[s.role],
    )
    if admin:
        return revise(actor, id, d)
    if p == MINE:
        return subscribe(actor, d)
    require(set(d) == {"version"})
    item = one(Enrollment.objects.select_for_update(), pk=id, owner=actor)
    check_version(item, d)
    require(not item.cancelled and item.expires > now(), "Abonnement déjà clos.", 409)
    require(
        item.mode != "paid"
        and getattr(getattr(item, "payment", None), "state", "")
        not in ("pending", "review", "paid"),
        "Paiement engagé. Contactez l’assistance.",
        409,
    )
    item.cancelled = now()
    item.version += 1
    item.save()
    audit(actor, "Abonnement ou devis annulé", item, actor)
    return dict(id=item.pk, version=item.version)
