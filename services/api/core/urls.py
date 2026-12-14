import base64, re, uuid
from django.urls import path
from django.core.exceptions import ValidationError
from django.db import transaction, IntegrityError
from django.http import JsonResponse
from rest_framework.decorators import api_view
from rest_framework.response import Response
from .lessons import *

routes = {
    "auth/challenges": "POST",
    "auth/verify": "POST",
    "auth/demo": "POST",
    "auth/logout": "POST",
    "auth/role": "POST",
    "me": "GET",
    "consents": "GET POST",
    "household/learners": "GET POST",
    "addresses": "GET POST",
    "addresses/<uuid:id>": "DELETE",
    "tutors/applications": "POST",
    "documents": "POST",
    "documents/<uuid:id>": "GET",
    "admin/applications": "GET",
    "admin/applications/<uuid:id>/decision": "POST",
    "me/offers": "GET PUT",
    "me/calendar": "PUT",
    "me/presence": "POST",
    "me/presence/<uuid:id>": "PUT DELETE",
    "searches": "POST",
    "searches/<uuid:id>": "GET DELETE",
    "quotes": "POST",
    "bookings": "GET POST",
    "bookings/<uuid:id>/actions": "POST",
    "bookings/<uuid:id>/meeting": "GET",
    "bookings/<uuid:id>/messages": "GET POST",
    "admin/tickets": "GET",
    "admin/tickets/<uuid:id>": "POST",
    "alerts": "GET",
}


def login(a, role):
    require(a.active and role in a.roles, "Accès refusé.", 403)
    token = secrets.token_urlsafe(32)
    Session.objects.create(
        owner=a, digest=digest(token), role=role, expires=now() + mins(480)
    )
    return {"token": token, "role": role}


def authenticate(r, p, d):
    if p == "auth/demo":
        require(settings.ENV in ["test", "local"])
        return login(
            one(
                Account.objects, fixture=True, phone="+225070000000" + str(d["account"])
            ),
            d["role"],
        )
    phone = re.sub(r"[ .-]", "", d["phone"])
    if len(phone) == 10:
        phone = "+225" + phone
    require(re.fullmatch(r"\+2250[157]\d{8}", phone), "Numéro ivoirien invalide.")
    key = "otp" + digest(phone)
    if p == "auth/challenges":
        limit("sms" + key, 3, 600)
        limit("delay" + key, 1, 30)
        code = f"{secrets.randbelow(1000000):06}"
        cache.set(key, digest(code), 300)
        return {"localCode": code}
    limit("try" + key, 5, 300)
    require(
        cache.get(key) == digest(d["code"]) and cache.delete(key),
        "Code invalide ou expiré.",
    )
    role = d["role"]
    require(role in ["parent", "teacher"])
    a, _ = Account.objects.get_or_create(
        phone=phone, defaults=dict(name="Mon compte", roles=[role])
    )
    return login(a, role)


def dispatch(r, p, id, s, d):
    a = s.owner
    t = now()
    get = r.method == "GET"

    def only(role):
        require(s.role == role, "Rôle interdit.", 403)

    if p in ("auth/logout", "auth/role"):
        s.delete()
        return login(a, d["role"]) if p == "auth/role" else {}
    if p == "me":
        return dict(
            name=a.name,
            role=s.role,
            roles=a.roles,
            approved=a.approved,
            reason=a.reason,
            bio=a.bio,
            language=a.language,
            calendar=a.calendar,
            fixture=a.fixture,
            subjects=list(
                Subject.objects.filter(active=True).values_list("title", flat=True)
            ),
            presence=Presence.objects.filter(tutor=a, end__gt=t)
            .values("id", "end")
            .first(),
        )
    if p == "alerts":
        return list(
            Event.objects.filter(recipient=a)
            .order_by("-created")
            .values("action", "created", "resource")[:50]
        )
    if p == "consents":
        if get:
            return list(
                a.consent_set.values("created", "purpose", "version", "granted")
            )
        require(d["purpose"] in ["gps", "marketing"] and type(d["granted"]) is bool)
        Consent.objects.create(owner=a, purpose=d["purpose"], granted=d["granted"])
        if not d["granted"] and d["purpose"] == "gps":
            Presence.objects.filter(tutor=a).delete()
        return {}
    if (
        p.startswith("addresses")
        or p in ["household/learners", "quotes"]
        or p.startswith("searches")
    ):
        only("parent")
    if p == "household/learners":
        if get:
            return list(a.child_set.values("id", "nickname", "grade", "goal"))
        return dict(
            id=Child.objects.create(
                owner=a,
                nickname=clean(d["nickname"], 24),
                grade=clean(d["grade"], 20),
                goal=d.get("goal", "")[:300],
            ).pk
        )
    if p == "addresses":
        if get:
            return list(
                a.home_set.filter(archived=False).values(
                    "id", "label", "area", "confirmed"
                )
            )
        limit("home" + str(a.pk), 10, 3600)
        confirmed = d.get("confirmed") is True
        area = clean(d["area"])
        center = {"Cocody": (-3.99, 5.35), "Angré": (-3.98, 5.401)}
        require(area in center)
        return dict(
            id=Home.objects.create(
                owner=a,
                label=clean(d["label"]),
                area=area,
                confirmed=confirmed,
                point=point(d) if confirmed else Point(*center[area], srid=4326),
                instructions=seal(clean(d["instructions"]) if confirmed else ""),
            ).pk
        )
    if p.startswith("addresses/"):
        h = one(a.home_set, pk=id)
        h.archived = True
        h.save()
        h.search_set.all().delete()
        return {}
    if p == "tutors/applications":
        only("teacher")
        a.name = clean(d["name"], 40)
        a.bio = clean(d["bio"], 500)
        a.language = clean(d["language"])
        a.approved = False
        a.reviewer = (
            Account.objects.filter(roles__contains=["verifier"], active=True)
            .exclude(pk=a.pk)
            .first()
        )
        a.reason = "En vérification"
        a.version += 1
        a.save()
        Presence.objects.filter(tutor=a).delete()
        return {}
    if p == "documents":
        only("teacher")
        data = base64.b64decode(d["data"], validate=True)
        require(
            d["kind"] in ["Identité", "Diplôme"]
            and data.startswith(b"%PDF-")
            and len(data) <= 2000000,
            "PDF requis, maximum 2 Mo.",
        )
        Document.objects.create(owner=a, data=cipher.encrypt(data), kind=d["kind"])
        return {}
    if p.startswith("documents/"):
        only("verifier")
        doc = one(Document.objects, pk=id, owner__reviewer=a)
        audit(a, "Lecture pièce", doc)
        return dict(data=base64.b64encode(cipher.decrypt(bytes(doc.data))).decode())
    if p.startswith("admin/applications"):
        only("verifier")
        qs = Account.objects.filter(reviewer=a).exclude(pk=a.pk)
        if get:
            return [
                dict(
                    id=u.pk,
                    name=u.name,
                    bio=u.bio,
                    approved=u.approved,
                    version=u.version,
                    docs=list(u.document_set.values("id", "kind")),
                )
                for u in qs
            ]
        u = one(qs.select_for_update(), pk=id)
        require(u.version == d["version"], "Dossier modifié.", 409)
        if d["approve"]:
            require(
                set(u.document_set.values_list("kind", flat=True))
                == {"Identité", "Diplôme"}
                and d["checked"] is True,
                "Contrôlez les deux justificatifs.",
            )
        u.approved = d["approve"] is True
        u.reason = clean(d["reason"], 400)
        u.version += 1
        u.save()
        if not u.approved:
            Presence.objects.filter(tutor=u).delete()
        audit(a, "Validation" if u.approved else "Révocation", u, u)
        return {}
    if p.startswith("admin/tickets"):
        only("support")
        qs = Ticket.objects.filter(agent=a)
        if get:
            return [
                dict(
                    id=x.id,
                    reason=x.reason,
                    state=x.state,
                    history=list(
                        Event.objects.filter(resource=x.booking_id).values(
                            "action", "created"
                        )
                    ),
                )
                for x in qs
            ]
        ticket = one(qs.select_for_update(), pk=id)
        require(d["state"] in ["En cours", "Décision", "Recours", "Clôturé"])
        ticket.state = d["state"]
        ticket.decision = clean(d["decision"], 500)
        ticket.save()
        audit(a, ticket.state, ticket, ticket.author)
        return {}
    if p.startswith("me/"):
        only("teacher")
    if p == "me/offers":
        if get:
            return list(
                a.offer_set.values(
                    "id",
                    "subject__title",
                    "grade",
                    "area",
                    "hourly",
                    "travel",
                    "radius",
                    "durations",
                    "version",
                    "active",
                )
            )
        require(
            d["radius"] in [2000, 5000, 10000]
            and 0 < d["hourly"] <= 1000000
            and 0 <= d["travel"] <= 100000
            and d["durations"]
            and set(d["durations"]) <= {60, 90, 120}
        )
        o, _ = Offer.objects.select_for_update().get_or_create(
            tutor=a,
            subject=one(Subject.objects, title=d["subject"], active=True),
            grade=clean(d["grade"]),
            area=clean(d["area"]),
            defaults={k: d[k] for k in ["hourly", "travel", "radius", "durations"]},
        )
        require(o.version == d.get("version", 1), "Offre modifiée.", 409)
        for k in ["hourly", "travel", "radius", "durations", "active"]:
            setattr(o, k, d.get(k, True))
        o.version += 1
        o.save()
        return {"id": o.pk}
    if p == "me/calendar":
        cal = d["calendar"]
        require(
            isinstance(cal, dict)
            and all(
                re.fullmatch(r"[0-6]|\d{4}-\d\d-\d\d", k)
                and all(0 <= x < y <= 1440 for x, y in v)
                for k, v in cal.items()
            )
        )
        a.calendar = cal
        a.save(update_fields=["calendar"])
        return {}
    if p == "me/presence":
        require(
            a.approved
            and a.consent_set.filter(purpose="gps")
            .order_by("-created")
            .values_list("granted", flat=True)
            .first(),
            "Validation et accord GPS requis.",
            403,
        )
        Presence.objects.filter(tutor=a).delete()
        live = Presence.objects.create(
            session=s, tutor=a, end=t + mins(60), expires=t + sec(90)
        )
        return dict(id=live.pk, end=live.end)
    if p.startswith("me/presence/"):
        live = one(Presence.objects.select_for_update(), tutor=a, pk=id)
        if r.method == "DELETE":
            live.delete()
            return {}
        return update(live, d, t)
    if p == "searches":
        limit("search" + str(a.pk), 60, 600)
        h = one(a.home_set, pk=d["home"], archived=False)
        f = {
            k: d[k]
            for k in [
                "grade",
                "subject",
                "duration",
                "radius",
                "budget",
                "language",
                "start",
            ]
            if k in d
        }
        if f.get("start"):
            require(date(f["start"]) > t, "Choisissez une date future.")
        search = Search.objects.create(
            session=s, home=h, filters=f, expires=t + mins(10)
        )
        return snapshot(search)
    if p.startswith("searches/"):
        search = one(s.search_set.select_for_update(), pk=id)
        if get:
            limit("refresh" + str(a.pk), 180, 60)
            return snapshot(search)
        search.delete()
        return {}
    if p == "quotes":
        search = one(s.search_set, pk=d["search"], expires__gt=t, home__archived=False)
        require(search.home.confirmed, "Confirmez un point précis avant la demande.")
        o = one(Offer.objects, pk=d["offer"])
        q = Quote(
            parent=a,
            home=search.home,
            offer=o,
            filters=search.filters,
            origin=search.pk,
            start=(
                date(search.filters["start"])
                if search.filters.get("start")
                else t + mins(45)
            ),
            price=cost(o, search.filters["duration"]),
            expires=t + mins(5),
        )
        recheck(q, q.start)
        q.save()
        return dict(id=q.pk, price=q.price, start=q.start, expires=q.expires)
    if p == "bookings":
        if get:
            return [summary(b) for b in visible(s).order_by("-created")]
        only("parent")
        return book(a, d)
    b = one(visible(s).select_for_update(of=("self",)), pk=id)
    if p.endswith("meeting"):
        return meeting(s, b)
    if p.endswith("messages"):
        if get:
            messages = b.message_set.filter(hidden=False).order_by("created")
            messages.exclude(sender=a).filter(read=None).update(read=t)
            return [
                dict(
                    id=m.id,
                    mine=m.sender == a,
                    text=m.text,
                    read=m.read,
                    created=m.created,
                )
                for m in messages
            ]
        d["action"] = "message"
    return command(s, b, d)


def process(r, p, id):
    d = r.data
    require(isinstance(d, dict))
    if p in ["auth/demo", "auth/challenges", "auth/verify"]:
        return authenticate(r, p, d)
    token = r.headers.get("Authorization", "").removeprefix("Bearer ") or r.COOKIES.get(
        "minprof", ""
    )
    s = (
        Session.objects.select_related("owner")
        .filter(digest=digest(token), expires__gt=now(), owner__active=True)
        .first()
    )
    require(s and s.role in s.owner.roles, "Reconnectez-vous.", 401)
    if p.startswith("bookings") and r.method == "POST" and d.get("action") != "pin":
        key = clean(r.headers.get("Idempotency-Key", ""))
        fingerprint = digest(str(id) + p + json.dumps(d, sort_keys=True) + s.role)
        receipt, new = Receipt.objects.select_for_update().get_or_create(
            owner=s.owner, key=key, defaults=dict(digest=fingerprint, result={})
        )
        require(receipt.digest == fingerprint, "Clé déjà utilisée.", 409)
        if not new:
            return receipt.result
        receipt.result = dispatch(r, p, id, s, d)
        receipt.save()
        return receipt.result
    return dispatch(r, p, id, s, d)


def endpoint(p, methods):
    @api_view(methods.split())
    def view(r, id=None):
        try:
            require(r.headers.get("X-Minprof") == "1", "Client non reconnu.", 403)
            with transaction.atomic():
                result = process(r, p, id)
            resp = Response(
                result, 422 if isinstance(result, dict) and "error" in result else 200
            )
            if (
                isinstance(result, dict)
                and "token" in result
                and r.headers.get("X-Mobile") != "1"
            ):
                resp.set_cookie(
                    "minprof",
                    result.pop("token"),
                    httponly=True,
                    secure=r.is_secure() or r.get_host().endswith(".site"),
                    samesite="Strict",
                )
            if p == "auth/logout":
                resp.delete_cookie("minprof")
        except (
            Failure,
            IntegrityError,
            KeyError,
            ValidationError,
            ValueError,
            TypeError,
            OverflowError,
            AttributeError,
        ) as ex:
            status = getattr(
                ex, "status", 409 if isinstance(ex, IntegrityError) else 422
            )
            resp = Response(
                dict(
                    code="MINPROF_" + str(status),
                    request_id=str(uuid.uuid4()),
                    message=getattr(
                        ex,
                        "message",
                        (
                            "Ce créneau est déjà pris."
                            if status == 409
                            else "Saisie invalide."
                        ),
                    ),
                ),
                status,
            )
        resp["Cache-Control"] = "no-store"
        return resp

    return view


def schema(request):
    paths = {}
    for p, methods in routes.items():
        paths["/api/v1/" + p.replace("<uuid:id>", "{id}")] = {
            method.lower(): dict(
                parameters=(
                    [
                        dict(
                            name="id",
                            **{"in": "path"},
                            required=True,
                            schema=dict(type="string", format="uuid"),
                        )
                    ]
                    if "<" in p
                    else []
                ),
                responses={
                    "200": {"description": "Résultat JSON"},
                    "default": {"description": "Erreur MINPROF"},
                },
            )
            for method in methods.split()
        }
    return JsonResponse(
        {
            "openapi": "3.0.3",
            "info": {"title": "MINPROF", "version": "1.0"},
            "paths": paths,
        }
    )


urlpatterns = [path("api/v1/" + p, endpoint(p, v)) for p, v in routes.items()] + [
    path("openapi.json", schema)
]
