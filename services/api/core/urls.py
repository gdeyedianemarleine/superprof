import base64, uuid
from django.urls import path
from django.core.exceptions import ValidationError
from django.db import transaction, IntegrityError
from django.http import JsonResponse
from rest_framework.decorators import api_view
from rest_framework.response import Response
from .lessons import *
from . import (
    pedagogy,
    privacy,
    recovery,
    operations,
    public_places,
    moderation,
    slots,
    schedule,
)

routes = {
    **privacy.ROUTES,
    **recovery.ROUTES,
    **operations.ROUTES,
    **moderation.ROUTES,
    **slots.ROUTES,
    "admin/education": "GET",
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
    phone = recovery.normalize(d["phone"])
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

    if p == "admin/education":
        only("admin")
        from .education_data import overview

        return overview()
    if p in slots.ROUTES:
        return slots.handle(r, p, id, s, d)
    if p in moderation.ROUTES:
        return moderation.handle(r, p, id, s, d)
    if p in operations.ROUTES:
        return operations.handle(r, p, id, s, d)
    if p in recovery.ROUTES:
        return recovery.handle(r, p, id, s, d)
    if p in privacy.ROUTES:
        return privacy.handle(r, p, id, s, d)
    if p in ("auth/logout", "auth/role"):
        s.delete()
        return login(a, d["role"]) if p == "auth/role" else {}
    if p == "me":
        return dict(
            session_id=str(s.pk),
            public_places=public_places.options() if s.role == "parent" else [],
            name=a.name,
            role=s.role,
            roles=a.roles,
            approved=a.approved,
            reason=a.reason,
            bio=a.bio,
            language=a.language,
            calendar=a.calendar,
            calendar_version=a.calendar_version,
            fixture=a.fixture,
            subjects=list(
                Subject.objects.filter(active=True).values_list("title", flat=True)
            ),
            presence=(
                Presence.objects.filter(tutor=a, end__gt=t, expires__gt=t)
                .values("id", "end", "expires")
                .first()
                if s.role == "teacher"
                else None
            ),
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
                a.consent_set.order_by("created").values(
                    "created", "purpose", "version", "granted"
                )
            )
        require(d["purpose"] in ["gps", "marketing"] and type(d["granted"]) is bool)
        a = one(Account.objects.select_for_update(), pk=a.pk, active=True)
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
        landmark = d.get("landmark")
        instructions = d.get("instructions", "")
        if "near" in d:
            origin = Point(*public_places.resolve(d), srid=4326)
        elif landmark is not None:
            # Exemple autonome. Ne jamais présenter ces repères comme des lieux géocodés.
            refs = {
                "cocody-marche": ("Cocody", -3.99, 5.35, "Marché du quartier"),
                "cocody-place": ("Cocody", -3.994, 5.353, "Place du quartier"),
                "angre-marche": ("Angré", -3.98, 5.401, "Marché du quartier"),
                "angre-place": ("Angré", -3.984, 5.404, "Place du quartier"),
            }
            require(
                confirmed and landmark in refs and refs[landmark][0] == area,
                "Confirmez le repère de votre quartier.",
            )
            _, lon, lat, label = refs[landmark]
            origin = Point(lon, lat, srid=4326)
            instructions = f"{label} (fictif) · {clean(instructions)}"
        elif confirmed:
            origin = point(d)
            instructions = clean(instructions)
        else:
            origin = Point(*center[area], srid=4326)
        if confirmed or "near" in d:
            from django.db import connection

            with connection.cursor() as cursor:
                cursor.execute(
                    "SELECT ST_DWithin(ST_SetSRID(ST_Point(%s,%s),4326)::geography,ST_SetSRID(ST_Point(%s,%s),4326)::geography,5000)",
                    [origin.x, origin.y, *center[area]],
                )
                require(
                    cursor.fetchone()[0],
                    "Point situé hors du rayon pilote de 5 km de ce quartier.",
                )
        return dict(
            id=Home.objects.create(
                owner=a,
                label=clean(d["label"]),
                area=area,
                confirmed=confirmed,
                point=origin,
                instructions=seal(instructions if confirmed else ""),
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
        a.save(
            update_fields=[
                "name",
                "bio",
                "language",
                "approved",
                "reviewer",
                "reason",
                "version",
            ]
        )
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
        a = Account.objects.select_for_update().get(pk=a.pk)
        if a.document_set.filter(kind=d["kind"]).exists() or a.approved:
            a.approved = False
            a.reason = "Nouvelle pièce en vérification"
            a.version += 1
            a.save(update_fields=["approved", "reason", "version"])
            Presence.objects.filter(tutor=a).delete()
        doc = Document.objects.create(
            owner=a, data=cipher.encrypt(data), kind=d["kind"]
        )
        audit(a, "Justificatif déposé", doc, a.reviewer)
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
                    docs=list(
                        u.document_set.order_by("kind", "-created")
                        .distinct("kind")
                        .values("id", "kind", "created")
                    ),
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
            for doc in u.document_set.order_by("kind", "-created").distinct("kind"):
                audit(a, "Justificatif validé", doc)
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
        qs = (
            Ticket.objects.filter(agent=a)
            .select_related("booking")
            .order_by("-created")
        )
        if get:
            return [
                dict(
                    id=x.id,
                    reason=x.reason,
                    version=x.version,
                    priority=x.booking.state == REVIEW,
                    state=x.state,
                    history=list(
                        Event.objects.filter(resource=x.booking_id).values(
                            "action", "created"
                        )
                    ),
                )
                for x in qs
            ]
        ticket = one(qs.select_for_update(of=("self",)), pk=id)
        require(d["state"] in ["En cours", "Décision", "Recours", "Clôturé"])
        require(ticket.state != "Clôturé", "Dossier déjà clôturé.", 409)
        require(
            ticket.version == d.get("version", ticket.version),
            "Dossier modifié, actualisez.",
            409,
        )
        ticket.version += 1
        ticket.state = d["state"]
        ticket.decision = clean(d["decision"], 500)
        if ticket.state == "Clôturé":
            from .resolution import resolve

            resolve(ticket, a, d)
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
            subject=one(
                Subject.objects.select_for_update(), title=d["subject"], active=True
            ),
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
        return schedule.update_schedule(a, d)
    if p == "me/presence":
        a = one(Account.objects.select_for_update(), pk=a.pk, active=True)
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
        require(
            live.session_id == s.pk
            or (
                a.fixture
                and live.session.digest == digest("bot" + str(int(a.phone[-1])))
            ),
            "Autre session de localisation.",
            403,
        )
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
        require(
            type(f["budget"]) is int
            and type(f["radius"]) is int
            and type(f["duration"]) is int
        )
        clean(f["subject"])
        clean(f["grade"], 20)
        require(isinstance(f.get("language", ""), str))
        if f.get("start"):
            require(date(f["start"]) > t, "Choisissez une date future.")
            f["start"] = date(f["start"]).isoformat()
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
        pedagogy.prepare_quote(q, d)
        recheck(q, q.start)
        q.save()
        return dict(
            id=q.pk,
            objective=q.objective,
            price=q.price,
            start=q.start,
            expires=q.expires,
        )
    if p == "bookings":
        if get:
            return [
                summary(b, s.role)
                for b in visible(s)
                .select_related(
                    "quote__home", "child", "tutor", "quote__parent", "moderation"
                )
                .order_by("-created")
            ]
        only("parent")
        return book(a, d)
    if p.endswith("/actions") and d.get("action") == "block":
        lock_pair_bookings(s, id)
    b = one(visible(s).select_for_update(of=("self",)), pk=id)
    if p.endswith("meeting"):
        return meeting(s, b)
    if p.endswith("messages"):
        if get:
            require(
                b.state != REVIEW and not banned(b.tutor, b.quote.parent),
                "Discussion suspendue.",
                403,
            )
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
    require(
        r.headers.get("X-Minprof-Session", str(s.pk)) == str(s.pk),
        "Session modifiée, reconnectez-vous.",
        401,
    )
    if (
        p.startswith("bookings")
        and r.method == "POST"
        and not (p.endswith("/actions") and d.get("action") == "pin")
    ):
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
                            (
                                "Numéro indisponible."
                                if p == "me/phone"
                                else "Ce créneau est déjà pris."
                            )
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
    from .contract import enrich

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
        enrich(
            {
                "openapi": "3.0.3",
                "info": {"title": "MINPROF", "version": "1.0"},
                "paths": paths,
            }
        )
    )


urlpatterns = [path("api/v1/" + p, endpoint(p, v)) for p, v in routes.items()] + [
    path("openapi.json", schema)
]
