import base64, uuid
from django.urls import path
from django.core.exceptions import ValidationError
from django.db import transaction, IntegrityError
from django.http import JsonResponse
from rest_framework.decorators import api_view
from rest_framework.response import Response
from .lessons import *
from . import (
    public_catalog,
    guardians,
    professional,
    homework,
    price_history,
    allowance,
    renewal,
    plan_refunds,
    finance_monitor,
    payouts,
    extensions,
    incidents,
    curriculum,
    cost_ledger,
    study_goals,
    teacher_goals,
    tutor_invites,
    report_templates,
    advisor,
    quality_insights,
    demand_report,
    marketing_optouts,
    verification_monitor,
    learner_progress,
    finance_targets,
    coverage_map,
    home_locations,
    account_records,
    duplicate_monitor,
    withdrawals,
    payout_history,
    review_replies,
    support_monitor,
    learning_monitor,
    tutor_links,
    fne,
    paid_plans,
    permissions,
    billing,
    subscription_monitor,
    payment_review,
    platform_status,
    school,
    campaigns,
    plans,
    library,
    learner_details,
    search_history,
    cms,
    recruitment,
    insights,
    family_budget,
    locations,
    pedagogy,
    privacy,
    recovery,
    sms,
    operations,
    public_places,
    moderation,
    slots,
    schedule,
    applications,
    verification,
    email_verification,
    checkout,
    profiles,
    message_cases,
    finance,
    admin_dashboard,
    favorites,
    coverage,
    settlements,
    packages,
    waitlist,
    materials,
    reconciliation,
)

routes = {
    "public/cms": "GET",
    **guardians.ROUTES,
    **professional.ROUTES,
    **homework.ROUTES,
    **price_history.ROUTES,
    **allowance.ROUTES,
    **renewal.ROUTES,
    **plan_refunds.ROUTES,
    **finance_monitor.ROUTES,
    **payouts.ROUTES,
    **extensions.ROUTES,
    **incidents.ROUTES,
    **curriculum.ROUTES,
    **cost_ledger.ROUTES,
    **study_goals.ROUTES,
    **teacher_goals.ROUTES,
    **tutor_invites.ROUTES,
    **report_templates.ROUTES,
    **advisor.ROUTES,
    **quality_insights.ROUTES,
    **demand_report.ROUTES,
    **marketing_optouts.ROUTES,
    **verification_monitor.ROUTES,
    **learner_progress.ROUTES,
    **finance_targets.ROUTES,
    **coverage_map.ROUTES,
    **home_locations.ROUTES,
    **account_records.ROUTES,
    **duplicate_monitor.ROUTES,
    **withdrawals.ROUTES,
    **payout_history.ROUTES,
    **review_replies.ROUTES,
    **support_monitor.ROUTES,
    **learning_monitor.ROUTES,
    **tutor_links.ROUTES,
    **fne.ROUTES,
    **paid_plans.ROUTES,
    **permissions.ROUTES,
    **billing.ROUTES,
    **subscription_monitor.ROUTES,
    **payment_review.ROUTES,
    **platform_status.ROUTES,
    **school.ROUTES,
    **campaigns.ROUTES,
    **plans.ROUTES,
    **library.ROUTES,
    **learner_details.ROUTES,
    **search_history.ROUTES,
    "public/tutor": "GET",
    "public/subjects": "GET",
    "public/contact": "POST",
    **cms.ROUTES,
    **recruitment.ROUTES,
    **insights.ROUTES,
    **family_budget.ROUTES,
    **locations.ROUTES,
    **email_verification.ROUTES,
    **checkout.ROUTES,
    **privacy.ROUTES,
    **recovery.ROUTES,
    **operations.ROUTES,
    **moderation.ROUTES,
    **slots.ROUTES,
    "admin/education": "GET",
    "auth/challenges": "POST",
    "auth/verify": "POST",
    **({"auth/demo": "POST"} if settings.TESTING else {}),
    "auth/logout": "POST",
    "auth/role": "POST",
    "me": "GET",
    "consents": "GET POST",
    "household/learners": "GET POST",
    "household/learners/<uuid:id>": "PUT",
    "addresses": "GET POST",
    "addresses/<uuid:id>": "DELETE",
    **applications.ROUTES,
    **message_cases.ROUTES,
    **finance.ROUTES,
    **admin_dashboard.ROUTES,
    **favorites.ROUTES,
    **coverage.ROUTES,
    **settlements.ROUTES,
    **packages.ROUTES,
    **waitlist.ROUTES,
    **materials.ROUTES,
    **reconciliation.ROUTES,
    "bookings/<uuid:id>/weekly": "GET POST",
    "bookings/<uuid:id>/reschedule": "POST",
    "bookings/<uuid:id>/assessment": "GET POST",
    "bookings/<uuid:id>/contact": "GET",
    **profiles.ROUTES,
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


def login(a, role, sms_verified=False):
    a = Account.objects.select_for_update().get(pk=a.pk)
    require(
        settings.TESTING or (sms_verified and not a.fixture),
        "Vérification SMS requise.",
        403,
    )
    require(a.active and role in a.roles, "Accès refusé.", 403)
    token = secrets.token_urlsafe(32)
    Session.objects.create(
        owner=a,
        digest=digest(token),
        role=role,
        expires=now() + mins(480),
        sms_verified=sms_verified,
    )
    return {"token": token, "role": role}


def authenticate(r, p, d):
    if p == "auth/demo":
        require(
            settings.TESTING and not settings.EXTERNAL,
            "Connexion par téléphone requise.",
            403,
        )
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
        return sms.challenge(key, phone, "Connexion")
    limit("try" + key, 5, 300)
    verified = sms.verify(key, d["code"])
    role = d["role"]
    if role in ("admin", "support", "verifier"):
        require(verified and sms.gateway_configured(), "Accès interne refusé.", 403)
        staff = Account.objects.filter(
            phone=phone, active=True, fixture=False, roles__contains=[role]
        ).first()
        require(
            staff and set(staff.roles) <= {"admin", "support", "verifier"},
            "Accès interne refusé.",
            403,
        )
        return login(staff, role, sms_verified=True)
    require(role in ["parent", "teacher"])
    a, _ = Account.objects.get_or_create(
        phone=phone, defaults=dict(name="Mon compte", roles=[role])
    )
    return login(a, role, sms_verified=verified)


def dispatch(r, p, id, s, d):
    permissions.enforce(s, p, r.method)
    a = s.owner
    t = now()
    get = r.method == "GET"

    def only(role):
        require(s.role == role, "Rôle interdit.", 403)

    for module in (
        guardians,
        professional,
        homework,
        price_history,
        allowance,
        renewal,
        plan_refunds,
        finance_monitor,
        payouts,
        extensions,
        incidents,
        curriculum,
        cost_ledger,
        study_goals,
        teacher_goals,
        tutor_invites,
        report_templates,
        advisor,
        quality_insights,
        demand_report,
        marketing_optouts,
        verification_monitor,
        learner_progress,
        finance_targets,
        coverage_map,
        home_locations,
        account_records,
        duplicate_monitor,
        withdrawals,
        payout_history,
        review_replies,
        support_monitor,
        learning_monitor,
        tutor_links,
        fne,
        paid_plans,
        permissions,
        billing,
        subscription_monitor,
        payment_review,
        platform_status,
        school,
        campaigns,
        plans,
        library,
        learner_details,
        search_history,
        cms,
        recruitment,
        insights,
        family_budget,
    ):
        if p in module.ROUTES:
            return module.handle(r, p, id, s, d)
    if p in locations.ROUTES:
        return locations.handle(r, p, s, d)
    if p in email_verification.ROUTES:
        return email_verification.handle(r, p, id, s, d)
    if p in checkout.ROUTES:
        return checkout.handle(r, p, id, s, d)
    if p == "admin/education":
        only("admin")
        from .education_data import overview

        return overview()
    if p in favorites.ROUTES:
        return favorites.handle(r, p, id, s, d)
    if p in reconciliation.ROUTES:
        return reconciliation.handle(r, p, id, s, d)
    if p in materials.ROUTES:
        return materials.handle(r, p, id, s, d)
    if p in waitlist.ROUTES:
        return waitlist.handle(r, p, id, s, d)
    if p in packages.ROUTES:
        return packages.handle(r, p, id, s, d)
    if p in settlements.ROUTES:
        return settlements.handle(r, p, id, s, d)
    if p in coverage.ROUTES:
        return coverage.handle(r, p, id, s, d)
    if p in admin_dashboard.ROUTES:
        return admin_dashboard.handle(r, p, id, s, d)
    if p in finance.ROUTES:
        return finance.handle(r, p, id, s, d)
    if p in message_cases.ROUTES:
        return message_cases.handle(r, p, id, s, d)
    if p in profiles.ROUTES:
        return profiles.handle(r, p, id, s, d)
    if p in applications.ROUTES:
        return applications.handle(r, p, id, s, d)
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
        return (
            login(a, d["role"], sms_verified=s.sms_verified) if p == "auth/role" else {}
        )
    if p == "me":
        return dict(
            session_id=str(s.pk),
            city=settings.CITY.name,
            areas=list(operations.zones.centers(a.fixture)),
            jeko_methods=(
                list(checkout.jeko.payment_methods()) if checkout.allowed(s) else []
            ),
            public_places=(
                public_places.options()
                if s.role == "parent" and settings.CITY_CODE == "abidjan"
                else []
            ),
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
            .order_by("-created", "-pk")
            .values("id", "action", "created", "resource")[:50]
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
        if not d["granted"] and d["purpose"] == "marketing":
            campaigns.CampaignPreference.objects.filter(owner=a).delete()
        if not d["granted"] and d["purpose"] == "gps":
            Presence.objects.filter(tutor=a).delete()
        return {}
    if (
        p.startswith("addresses")
        or p in ["household/learners", "quotes"]
        or p.startswith("searches")
    ):
        only("parent")
    if p == "household/learners/<uuid:id>":
        only("parent")
        learner = one(a.child_set.select_for_update(), pk=id)
        require(set(d) - {"previous_grade"} == {"nickname", "grade", "goal"})
        learner.nickname = clean(d["nickname"], 24)
        learner_details.update_grade(learner, a, d, clean(d["grade"], 20))
        require(isinstance(d["goal"], str) and len(d["goal"]) <= 300)
        learner.goal = d["goal"].strip()
        learner.save(update_fields=["nickname", "grade", "goal"])
        return dict(id=learner.pk)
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
        center = operations.zones.centers(a.fixture)
        require(area in center)
        require(settings.TESTING or "landmark" not in d, "Repère non disponible.")
        landmark = d.get("landmark")
        instructions = d.get("instructions", "")
        if "near" in d:
            origin = Point(*public_places.resolve(d), srid=4326)
        elif landmark is not None:
            from .management.commands.demo import test_landmark

            origin, instructions = test_landmark(
                confirmed, landmark, area, instructions
            )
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
        h.waitentry_set.all().delete()
        return {}
    if p == "documents":
        only("teacher")
        from .identity_scan import validate_pdf

        require(d["kind"] in ["Identité", "Diplôme"])
        limit("doc:" + str(a.pk), 12, 600)
        data = validate_pdf(base64.b64decode(d["data"], validate=True))
        a = Account.objects.select_for_update().get(pk=a.pk)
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
        doc = one(
            Document.objects.exclude(owner=a),
            pk=id,
            owner__reviewer=a,
            owner__fixture=a.fixture,
        )
        require(
            verification.latest(doc.owner).filter(kind=doc.kind).first().pk == doc.pk,
            "Pièce remplacée, actualisez le dossier.",
            409,
        )
        from .identity_scan import validate_pdf

        # Recontrôle des fichiers antérieurs à la mise en place de l’analyse.
        data = validate_pdf(cipher.decrypt(bytes(doc.data)))
        audit(a, "Lecture pièce", doc)
        return dict(data=base64.b64encode(data).decode())
    if p.startswith("admin/applications"):
        only("verifier")
        return verification.review(a, None if get else id, d)
    if p.startswith("admin/tickets"):
        only("support")
        qs = (
            Ticket.objects.filter(
                agent=a,
                author__fixture=a.fixture,
                booking__tutor__fixture=a.fixture,
                booking__quote__parent__fixture=a.fixture,
            )
            .exclude(author=a)
            .exclude(booking__tutor=a)
            .exclude(booking__quote__parent=a)
            .select_related("booking")
            .order_by("-created")
        )
        if get:
            return [
                dict(
                    id=x.id,
                    reason=x.reason,
                    kind=x.kind,
                    reply=x.reply,
                    replied_at=x.replied_at,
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
        if ticket.kind == "absence":
            require(
                type(d.get("version")) is int,
                "Actualisez la déclaration avant de décider.",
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
        return profiles.save_offer(a, d)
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
        from .geo import preferences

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
        f.update(preferences(d))
        require(("subjects" in d) != ("subject" in d), "Choisissez les matières.")
        requested = d.get("subjects", [d.get("subject")])
        require(isinstance(requested, list) and 1 <= len(requested) <= 20)
        titles = [clean(title) for title in requested]
        require(len(set(titles)) == len(titles), "Une matière apparaît plusieurs fois.")
        f["subject"] = titles[0]
        if len(titles) > 1:
            # Keep partial matches possible when a discipline is in the catalogue
            # but temporarily has no tutor for this grade.
            require(
                Subject.objects.filter(active=True, title__in=titles).count()
                == len(titles),
                "Cette matière n’est pas proposée. Vérifiez votre sélection.",
            )
            f["subjects"] = titles
        f["grade"] = clean(f["grade"], 20)
        if "replacement" in d:
            only("parent")
            require(isinstance(d["replacement"], str))
            previous = one(
                Booking.objects.select_related("quote", "tutor"),
                pk=d["replacement"],
                quote__parent=a,
                state="Annulée",
            )
            require(not banned(a, previous.tutor), "Remplacement indisponible.", 403)
            require(
                h.confirmed
                and titles == [previous.quote.filters["subject"]]
                and f["grade"] == previous.quote.filters["grade"]
                and f["duration"] == previous.quote.price["duration"],
                "Vérifiez le lieu, la matière, la classe et la durée du cours.",
            )
            f["excludeTutor"] = str(previous.tutor_id)
        require(
            Offer.objects.filter(
                subject__title__in=titles,
                subject__active=True,
                active=True,
                grade=f["grade"],
                durations__contains=[f["duration"]],
                tutor__active=True,
                tutor__roles__contains=["teacher"],
                tutor__approved=True,
                tutor__fixture=a.fixture,
            ).exists(),
            "Cette matière n’est pas proposée pour cette classe et cette durée. Modifiez votre sélection.",
        )
        require(isinstance(f.get("language", ""), str))
        if f.get("start"):
            require(date(f["start"]) > t, "Choisissez une date future.")
            f["start"] = date(f["start"]).isoformat()
        search = Search.objects.create(
            session=s, home=h, filters=f, expires=t + mins(10)
        )
        results = snapshot(search)

        search_history.remember(s, f)
        return results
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
        o = one(Offer.objects.select_related("subject"), pk=d["offer"])
        filters = search.filters.copy()
        require(
            filters.pop("excludeTutor", None) != str(o.tutor_id),
            "Choisissez un autre répétiteur.",
            409,
        )
        for key in ("sort", "weights", "minRating", "publicName"):
            filters.pop(key, None)
        if "subjects" in filters:
            # Une séance, un tarif et un suivi pédagogique pour la matière choisie.
            require(
                o.subject.title in filters.pop("subjects"), "Offre hors recherche.", 409
            )
            filters["subject"] = o.subject.title
        q = Quote(
            parent=a,
            home=search.home,
            offer=o,
            filters=filters,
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
                for b in finance.classified(visible(s), s.owner.fixture)
                .select_related(
                    "quote__home",
                    "child",
                    "tutor",
                    "quote__parent",
                    "moderation",
                    "checkout",
                )
                .order_by("-created")
            ]
        only("parent")
        return book(a, d)
    if p.endswith("/actions") and d.get("action") == "block":
        lock_pair_bookings(s, id)
    b = one(visible(s).select_for_update(of=("self",)), pk=id)
    if p.endswith("/weekly"):
        from . import weekly

        return weekly.handle(r, s, b, d)
    if p.endswith("/reschedule"):
        from . import reschedule

        return reschedule.handle(r, s, b, d)
    if p.endswith("/assessment"):
        from . import assessment

        return assessment.handle(r, s, b, d)
    if p.endswith("contact"):
        return teacher_contact(s, b)
    if p.endswith("meeting"):
        return meeting(s, b)
    if p.endswith("messages"):
        if get:
            require(
                b.state != REVIEW and not banned(b.tutor, b.quote.parent),
                "Discussion suspendue.",
                403,
            )
            return message_cases.thread(b, a, t)
        d["action"] = "message"
    return command(s, b, d)


def process(r, p, id):
    if p == "public/tutor":
        return public_catalog.public_tutor(r)
    if p == "public/subjects":
        return public_catalog.listing(r)
    if p == "public/contact":
        return cms.public_contact(r)
    if p == "public/cms":
        return cms.public_pages(r)
    d = r.data
    require(isinstance(d, dict))
    mobile = r.headers.get("X-Mobile") == "1"
    web_only = "Espace du personnel disponible sur le Web uniquement."
    if mobile and p in ("auth/demo", "auth/verify", "auth/role"):
        require(d.get("role") in ("parent", "teacher"), web_only, 403)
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
    require(not (s and settings.EXTERNAL and s.owner.fixture), "Reconnectez-vous.", 401)
    require(s and s.role in s.owner.roles, "Reconnectez-vous.", 401)
    if not settings.TESTING and p != "auth/logout":
        require(s.sms_verified and not s.owner.fixture, "Reconnectez-vous.", 401)
    if mobile and p != "auth/logout":
        require(s.role in ("parent", "teacher"), web_only, 403)
    if s.role in ("admin", "support", "verifier") and not s.owner.fixture:
        require(
            s.sms_verified
            and sms.gateway_configured()
            and set(s.owner.roles) <= {"admin", "support", "verifier"},
            "Accès interne refusé.",
            403,
        )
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
                and p in ("auth/verify", "auth/demo", "auth/role")
                and "token" in result
                and r.headers.get("X-Mobile") != "1"
            ):
                resp.set_cookie(
                    "minprof",
                    result.pop("token"),
                    httponly=True,
                    secure=settings.PRODUCTION
                    or r.is_secure()
                    or r.get_host().endswith(".site"),
                    samesite="Strict",
                )
            if p == "auth/logout":
                resp.delete_cookie("minprof", samesite="Strict")
                if settings.PRODUCTION:
                    resp.cookies["minprof"]["secure"] = True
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
        if p == "auth/demo":
            continue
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
