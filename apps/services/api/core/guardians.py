"""P033–034. Accès délégué à une synthèse sans identité ni horaires."""

from datetime import timedelta
from secrets import token_hex
from django.db.models import F, Q
from .common import audit, banned, digest, limit, now, one, require
from .models import Account, Block, Booking, Child, GuardianGrant, Session
from .recovery import normalize

ROOT = "me/guardians"
ACCEPT = ROOT + "/accept"
ROUTES = {ROOT: "GET POST", ACCEPT: "POST", ROOT + "/<uuid:id>": "GET POST"}


def binding(phone):
    return digest("guardian-phone/" + phone)


def secret_hash(code):
    return digest("guardian-token/" + code)


def handle(r, p, id, s, d):
    require(
        s.role == "parent" and s.sms_verified and not s.owner.fixture,
        "Connexion parent par SMS requise.",
        403,
    )
    read = r.method == "GET"
    require(not r.query_params and (not read or not d))
    actor = one(
        Account.objects.select_for_update(),
        pk=s.owner_id,
        active=True,
        fixture=False,
        roles__contains=["parent"],
    )
    require(
        Session.objects.filter(
            pk=s.pk, owner=actor, role="parent", sms_verified=True, expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    phone_hash = binding(actor.phone)
    active = GuardianGrant.objects.filter(
        revoked=False, expires__gt=now(), child__owner_id=F("owner_id")
    )
    if p == ROOT and not read:
        limit("guardian-create:" + str(actor.pk), 10, 3600)
        require(set(d) == {"phone", "child"} and isinstance(d["child"], str))
        phone = normalize(d["phone"])
        require(phone != actor.phone, "Indiquez le numéro du second responsable.")
        child = one(Child.objects.select_for_update(), owner=actor, pk=d["child"])
        require(
            not active.filter(child=child).exists(),
            "Retirez d’abord le partage existant pour cet enfant.",
            409,
        )
        code = token_hex(10).upper()
        grant = GuardianGrant.objects.create(
            owner=actor,
            child=child,
            phone_hash=binding(phone),
            secret=secret_hash(code),
            expires=now() + timedelta(days=1),
        )
        audit(actor, "Invitation familiale créée", grant)
        return dict(id=grant.pk, code=code, expires=grant.expires)
    if p == ACCEPT:
        limit("guardian-accept:" + str(actor.pk), 12, 600)
        require(set(d) == {"code"} and isinstance(d["code"], str))
        code = d["code"].strip().upper()
        grant = (
            active.select_for_update(of=("self",))
            .filter(
                recipient=None,
                secret=secret_hash(code),
                phone_hash=phone_hash,
                owner__active=True,
                owner__fixture=False,
                owner__roles__contains=["parent"],
            )
            .first()
        )
        require(
            grant
            and grant.owner_id != actor.pk
            and not banned(actor, grant.owner)
            and grant.expires > now(),
            "Invitation invalide, expirée ou déjà utilisée.",
            404,
        )
        grant.recipient = actor
        grant.secret = None
        grant.expires = now() + timedelta(days=30)
        grant.save()
        audit(actor, "Invitation familiale acceptée", grant, grant.owner)
        return {"id": grant.pk}
    sent = Q(owner=actor)
    incoming = (
        Q(
            recipient=actor,
            phone_hash=phone_hash,
            owner__active=True,
            owner__fixture=False,
            owner__roles__contains=["parent"],
        )
        & ~Q(owner_id__in=Block.objects.filter(owner=actor).values("target_id"))
        & ~Q(owner_id__in=Block.objects.filter(target=actor).values("owner_id"))
    )
    rows = active.filter(sent | incoming)
    if p == ROOT:
        children = list(
            Child.objects.filter(owner=actor)
            .order_by("created")
            .values("id", "nickname", "grade")
        )
        items = [
            dict(
                id=g.pk,
                owned=g.owner_id == actor.pk,
                active=bool(g.recipient_id),
                expires=g.expires,
                grade=g.child.grade if g.owner_id == actor.pk else None,
                nickname=g.child.nickname if g.owner_id == actor.pk else None,
            )
            for g in rows.select_related("child").order_by("-created")
        ]
        return dict(children=children, items=items)
    grant = one(rows.select_for_update(of=("self",)), pk=id)
    if not read:
        require(d == {"action": "revoke"})
        grant.revoked = True
        grant.secret = None
        grant.phone_hash = ""
        grant.save()
        audit(
            actor,
            "Accès familial retiré",
            grant,
            grant.recipient if actor.pk == grant.owner_id else grant.owner,
        )
        return dict(revoked=True)
    require(grant.recipient_id and grant.expires > now(), "Invitation en attente.", 409)
    stamp = now()
    lessons = Booking.objects.filter(
        child_id=grant.child_id,
        quote__parent=grant.owner_id,
        tutor__fixture=False,
        state="Terminée",
        start__gte=stamp - timedelta(days=30),
        start__lte=stamp,
    )
    audit(actor, "Lecture du bilan familial partagé", grant)
    return dict(
        completed=lessons.count(),
        assessed=lessons.exclude(assessment={}).count(),
        updated=stamp,
    )
