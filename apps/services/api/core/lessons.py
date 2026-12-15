from django.utils.crypto import salted_hmac
from .ticket_assignment import initial_agent
from .profiles import public_name
from .public_text import clean_public, display_public
from .geo import *
from . import pedagogy, moderation

WAIT = "En attente"
ALT = "Contre-proposition"
OK = "Confirmée"
WAY = "En route"
HERE = "Sur place"
RUN = "En cours"
CHECK = "À valider"
DONE = "Terminée"
REVIEW = "En revue"
OPEN = [WAIT, ALT]
BEFORE = [OK, WAY, HERE]


def book(a, d):
    q = one(Quote.objects.select_for_update(), pk=d["quote"], parent=a)
    require(q.expires > now() and not q.home.archived, "Devis expiré.", 410)
    child = one(
        Child.objects.select_for_update(),
        pk=d["child"],
        owner=a,
        grade=q.filters["grade"],
    )
    pedagogy.validate_learner(q, child)
    recheck(q, q.start)
    limit_time = mins(720 if q.filters.get("start") else 5)
    b = Booking.objects.create(
        quote=q,
        child=child,
        tutor=q.offer.tutor,
        start=q.start,
        deadline=min(q.start, now() + limit_time),
        meeting=seal(
            dict(
                lat=q.home.point.y,
                lon=q.home.point.x,
                instructions=open_box(q.home.instructions),
            )
        ),
    )
    Allocation.objects.create(
        booking=b,
        child=child,
        tutor=b.tutor,
        lesson=(b.start, b.start + mins(q.price["duration"])),
    )
    audit(a, WAIT, b, b.tutor)
    return dict(id=str(b.pk), deadline=b.deadline.isoformat())


def visible(s):
    q = Booking.objects.all()
    if s.role == "parent":
        return q.filter(quote__parent=s.owner, tutor__fixture=s.owner.fixture)
    if s.role == "teacher":
        return q.filter(tutor=s.owner, quote__parent__fixture=s.owner.fixture)
    return q.none()


def absence_summary(b, role):
    ticket = b.ticket_set.filter(kind="absence").first()
    if not ticket:
        return None
    author = "teacher" if ticket.author_id == b.tutor_id else "parent"
    return dict(
        author=author,
        reason=ticket.reason if role == author else "",
        reply=ticket.reply if role != author else "",
        can_reply=role != author
        and ticket.state != "Clôturé"
        and ticket.replied_at is None,
        state=ticket.state,
        decision=ticket.decision,
    )


def contact_allowed(b, t, blocked):
    return (
        b.state in BEFORE + [RUN]
        and not blocked
        and not b.closed
        and b.tutor.approved
        and b.tutor.active
        and b.quote.parent.active
        and b.tutor.fixture == b.quote.parent.fixture
        and t < b.start + mins(b.quote.price["duration"])
    )


def teacher_contact(s, b):
    require(
        s.role == "parent" and s.owner_id == b.quote.parent_id,
        "Accès réservé au parent.",
        403,
    )
    require(
        contact_allowed(b, now(), banned(b.tutor, b.quote.parent)),
        "Coordonnées indisponibles pour cette séance.",
        403,
    )
    require(
        Session.objects.filter(
            pk=s.pk, owner_id=b.quote.parent_id, expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    audit(s.owner, "Consultation des coordonnées", b)
    return dict(name=b.tutor.name, phone=b.tutor.phone)


def learner_ref(booking, role, blocked):
    """Group a teacher's accepted lessons without exposing a global child ID."""
    if role != "teacher" or blocked or booking.state not in BEFORE + [RUN, CHECK, DONE]:
        return None
    return salted_hmac(
        "minprof.teacher.learner.v1",
        f"{booking.tutor_id}:{booking.child_id}",
        algorithm="sha256",
    ).hexdigest()


def summary(b, role="teacher"):
    from . import reschedule

    parent = role == "parent"
    blocked = banned(b.tutor, b.quote.parent)
    t = now()
    contact = contact_allowed(b, t, blocked)
    upcoming = contact and b.state == OK and t < b.start
    show_name = parent or (not blocked and b.state in BEFORE + [RUN, CHECK, DONE])
    tickets = b.ticket_set.filter(author_id=b.quote.parent_id if parent else b.tutor_id)
    learning = pedagogy.learning_summary(b, parent=parent)
    if blocked and not parent:
        learning.update(
            objective="",
            observation="",
            exercise="",
            correction="",
            followup_at=None,
            reminder=False,
            result="",
        )
    return dict(
        id=b.pk,
        mode="home",
        can_contact=parent and contact,
        can_repeat=parent and upcoming,
        reschedule=reschedule.status(b, role) if upcoming and b.reschedule else None,
        online_request=b.online_request if not blocked else "",
        can_request_online=parent and upcoming and not b.online_request,
        can_reply_online=not parent and upcoming and b.online_request == "requested",
        child=b.child_id if parent else None,
        learner_ref=learner_ref(b, role, blocked),
        blocked=blocked,
        nickname=(
            b.child.nickname
            if show_name
            else f"Élève · {display_public(b.quote.filters['grade'])}"
        ),
        grade=display_public(b.quote.filters["grade"]),
        **learning,
        tutor=public_name(b.tutor.name),
        area=b.quote.home.area,
        subject=b.quote.filters["subject"],
        price=b.quote.price,
        start=b.start,
        deadline=b.deadline,
        state=b.state,
        version=b.version,
        report=b.report if show_name else {},
        payment=b.payment,
        settlement=(
            getattr(b, "status", None)
            if b.state == DONE
            or (
                b.state in (REVIEW, "Clôturée par assistance")
                and getattr(b, "finished", None)
            )
            else None
        ),
        checkout=(
            b.checkout.state
            if parent and not blocked and hasattr(b, "checkout")
            else ""
        ),
        online_eligible=parent
        and not blocked
        and b.state == DONE
        and not b.tutor.fixture
        and not b.payment
        and not b.ticket_set.exclude(state="Clôturé").exists(),
        cancelled_by=b.cancelled_by,
        cancel_reason=b.cancel_reason if role == b.cancelled_by else "",
        absence=None if blocked or b.state == REVIEW else absence_summary(b, role),
        rating=b.rating,
        **moderation.review_fields(b, parent, blocked),
        tickets=list(tickets.values("id", "state", "decision")),
        history=list(
            Event.objects.filter(resource=b.pk)
            .order_by("created")
            .values("action", "created")
        ),
    )


def cancel(b, state):
    b.reschedule = {}
    b.reminder_set.all().delete()
    b.state = state
    b.closed = now()
    b.meeting = ""
    b.pin = ""
    Allocation.objects.filter(booking=b).delete()


def issue(b, a, reason, kind=""):
    return Ticket.objects.create(
        booking=b,
        author=a,
        kind=kind,
        agent=initial_agent(b, a),
        reason=clean(reason, 500),
    )


def pair_bookings(first, second):
    return Booking.objects.filter(
        Q(quote__parent_id=first, tutor_id=second)
        | Q(quote__parent_id=second, tutor_id=first)
    )


def lock_pair_bookings(s, booking_id):
    """Ordre commun si les deux adultes signalent simultanément deux séances."""
    booking = one(visible(s), pk=booking_id)
    list(
        pair_bookings(booking.tutor_id, booking.quote.parent_id)
        .select_for_update(of=("self",))
        .order_by("pk")
        .values_list("pk", flat=True)
    )


def protect(b, actor, other, reason, message_id=None):
    """Suspendre les échanges et confier les engagements au support en conservant les preuves."""
    if message_id is not None:
        message = one(b.message_set, pk=message_id, sender=other)
    _, created = Block.objects.get_or_create(owner=actor, target=other)
    require(created, "Contact déjà bloqué.", 409)
    ticket = issue(b, actor, reason)
    if message_id is not None:
        # Référence privée sans corps du message ni coordonnées.
        audit(actor, f"Message signalé {message.pk}", ticket)
    related = pair_bookings(actor.pk, other.pk)
    Reminder.objects.filter(booking__in=related).delete()
    pending = related.exclude(pk=b.pk).filter(state__in=OPEN + BEFORE + [RUN, CHECK])
    for item in [b, *pending]:
        # Garder les allocations confirmées pendant l’instruction du dossier.
        if item.state in OPEN:
            Allocation.objects.filter(booking=item).delete()
        audit(actor, "Signalement · " + item.state, item)
        item.state = REVIEW
        item.reschedule = {}
        item.pin = ""
        item.pin_end = None
        item.followup_reminder = False
        item.version += 1
        item.save()
        if item.pk != b.pk:
            audit(actor, f"Séance associée {item.pk}", ticket)
    audit(actor, "Signalement prioritaire", ticket, ticket.agent)
    return {"state": b.state, "version": b.version, "ticket": str(ticket.pk)}


def command(s, b, d):
    a = s.owner
    parent = s.role == "parent"
    x = d["action"]
    t = now()
    q = b.quote
    require(d["version"] == b.version, "Séance modifiée, actualisez.", 409)
    other = b.tutor if parent else q.parent
    if x == "block":
        return protect(b, a, other, d["reason"], d.get("message_id"))
    require(
        b.state != REVIEW and not banned(a, other),
        "Contact suspendu. Consultez l’assistance.",
        409,
    )
    if b.state in OPEN:
        require(t < b.deadline, "Demande expirée.", 410)
    end = b.start + mins(q.price["duration"])

    def allowed(test):
        require(test, "Action indisponible.", 409)

    if x in ("paid", "received"):
        allowed(
            not Checkout.objects.filter(booking=b)
            .exclude(state__in=["error", "cancelled"])
            .exists()
        )
        require(
            not b.ticket_set.filter(kind="absence").exclude(state="Clôturé").exists(),
            "Paiement suspendu pendant l’examen de l’absence.",
            409,
        )

    if x in ("online_request", "online_withdraw", "online_reply"):
        allowed(b.state == OK and t < b.start and contact_allowed(b, t, False))
        if x == "online_request":
            allowed(parent and not b.online_request)
            b.online_request = "requested"
        elif x == "online_withdraw":
            allowed(parent and b.online_request in ("requested", "interested"))
            b.online_request = "withdrawn"
        else:
            allowed(not parent and b.online_request == "requested")
            require(type(d.get("interested")) is bool, "Réponse explicite requise.")
            b.online_request = "interested" if d["interested"] else "declined"
    elif x == "accept":
        allowed((parent and b.state == ALT) or (not parent and b.state == WAIT))
        require(d.get("arrivalConfirmed") is True, "Confirmez l’heure d’arrivée.")
        # La vue détient déjà le verrou de la séance dans transaction.atomic.
        accounts = list(
            Account.objects.select_for_update()
            .filter(pk__in=[b.tutor_id, q.parent_id])
            .order_by("id")
        )
        require(
            len(accounts) == 2 and all(u.active for u in accounts),
            "Compte indisponible.",
            409,
        )
        Child.objects.select_for_update().get(pk=b.child_id)
        Offer.objects.select_for_update().get(pk=q.offer_id)
        require(now() < b.deadline, "Demande expirée.", 410)
        recheck(q, b.start, b.pk)
        t = now()
        require(t < b.deadline, "Demande expirée.", 410)
        Allocation.objects.filter(booking=b).update(
            reserved=(b.start - mins(10), end + mins(10))
        )
        b.state = OK
        for interval in (1440, 60):
            due = b.start - mins(interval)
            if due > t:
                for recipient in (b.tutor, b.quote.parent):
                    Reminder.objects.create(
                        booking=b,
                        due=due,
                        recipient=recipient,
                        label=(
                            "Cours demain"
                            if interval == 1440
                            else "Cours dans une heure"
                        ),
                    )
    elif x == "counter":
        allowed(not parent and b.state == WAIT)
        b.start = date(d["start"])
        require(b.start > b.deadline)
        recheck(q, b.start, b.pk)
        Allocation.objects.filter(booking=b).update(
            lesson=(b.start, b.start + mins(q.price["duration"]))
        )
        b.state = ALT
    elif x == "refuse":
        allowed(
            not parent
            and b.state == WAIT
            and d["reason"] in ["Indisponible", "Trajet impossible"]
        )
        cancel(b, "Refusée")
    elif x == "cancel":
        allowed(b.state in BEFORE or (parent and b.state in OPEN))
        b.cancelled_by = s.role
        b.cancel_reason = clean(d["reason"])
        cancel(b, "Annulée")
    elif x == "depart":
        allowed(not parent and b.state == OK)
        b.state = WAY
        b.reschedule = {}
    elif x == "arrive":
        allowed(not parent and b.state == WAY)
        b.state = HERE
    elif x == "pin":
        allowed(parent and b.state == HERE and b.attempts < 5)
        limit("pin" + str(b.pk), 5, 600)
        code = f"{secrets.randbelow(1000000):06}"
        b.pin = digest(str(b.pk) + code)
        b.pin_end = t + mins(10)
        b.save()
        return {"code": code}
    elif x == "start":
        allowed(
            not parent
            and b.state == HERE
            and b.pin
            and b.attempts < 5
            and b.pin_end > t
        )
        if not hmac.compare_digest(b.pin, digest(str(b.pk) + d["code"])):
            b.attempts += 1
            b.save()
            return {"error": "Code incorrect."}
        b.pin = ""
        b.state = RUN
    elif x == "report":
        allowed(not parent and b.state == RUN)
        b.report = {
            k: clean(d[k], 800)
            for k in ["acquis", "difficultés", "devoirs", "suite", "durée"]
        }
        pedagogy.save_observation(b, d)
        b.state = CHECK
        for hours in [24, 48]:
            Reminder.objects.create(
                booking=b,
                due=t + mins(hours * 60),
                recipient=b.quote.parent,
                label="Valider le bilan" if hours == 24 else "Revue assistance",
            )
    elif x == "finish":
        allowed(parent and b.state == CHECK)
        b.reminder_set.all().delete()
        b.state = DONE
        from . import packages

        packages.consume(b)
        b.closed = t
        pedagogy.schedule_followup(b, d)
    elif x == "followup":
        allowed(parent and b.state == DONE)
        pedagogy.record_followup(b, d)
    elif x == "delay":
        allowed(not parent and b.state in [OK, WAY])
        delay = d["minutes"]
        require(isinstance(delay, int) and 0 < delay <= 120)
        Message.objects.create(
            booking=b,
            sender=a,
            text=f"Retard annoncé de {delay} minutes. Le parent peut annuler sans frais.",
        )
    elif x == "paid":
        allowed(parent and b.state == DONE and not b.payment)
        b.payment = "Déclaré payé"
    elif x == "received":
        allowed(not parent and b.payment == "Déclaré payé")
        b.payment = "Réception confirmée"
    elif x == "review":
        allowed(parent and b.state == DONE and not b.rating)
        require(type(d["rating"]) is int and d["rating"] in range(1, 6))
        b.rating = d["rating"]
        b.review = clean_public(d["text"], 400)
    elif x == "dispute":
        issue(b, a, d["reason"])
    elif x == "absence":
        allowed(b.state in [OK, HERE] and t >= b.start + mins(15))
        allowed(not b.ticket_set.filter(kind="absence").exists())
        issue(b, a, d.get("reason"), kind="absence")
    elif x == "absence_reply":
        ticket = b.ticket_set.select_for_update().filter(kind="absence").first()
        allowed(
            ticket
            and ticket.author_id == other.pk
            and ticket.state != "Clôturé"
            and ticket.replied_at is None
        )
        ticket.reply = clean(d.get("reason"), 500)
        ticket.replied_at = t
        ticket.version += 1
        ticket.save(update_fields=["reply", "replied_at", "version"])
        audit(a, "Réponse à une absence", ticket, ticket.agent)
    elif x == "message":
        allowed(not b.closed or t < b.closed + mins(90 * 1440))
        Message.objects.create(booking=b, sender=a, text=clean_public(d["text"], 1500))
    else:
        raise Failure("Action inconnue.", 422)
    b.version += 1
    b.save()
    audit(
        a,
        x + (" · " + d["reason"] if x == "refuse" else ""),
        b,
        b.tutor if parent else q.parent,
    )
    return {"state": b.state, "version": b.version}


def meeting(s, b):
    require(
        s.role == "teacher"
        and b.state in BEFORE + [RUN]
        and b.tutor.active
        and b.tutor.approved
        and b.quote.parent.active
        and b.tutor.fixture == b.quote.parent.fixture
        and not banned(b.tutor, b.quote.parent)
        and b.start - mins(60) <= now() < b.start + mins(b.quote.price["duration"]),
        "Adresse indisponible hors rendez-vous.",
        403,
    )
    audit(s.owner, "Lecture du rendez-vous", b)
    return open_box(b.meeting)
