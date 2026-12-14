from .geo import *

WAIT = "En attente"
ALT = "Contre-proposition"
OK = "Confirmée"
WAY = "En route"
HERE = "Sur place"
RUN = "En cours"
CHECK = "À valider"
DONE = "Terminée"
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
        return q.filter(quote__parent=s.owner)
    if s.role == "teacher":
        return q.filter(tutor=s.owner)
    return q.none()


def summary(b):
    return dict(
        id=b.pk,
        child=b.child_id,
        nickname=b.child.nickname,
        tutor=b.tutor.name,
        area=b.quote.home.area,
        subject=b.quote.filters["subject"],
        price=b.quote.price,
        start=b.start,
        deadline=b.deadline,
        state=b.state,
        version=b.version,
        report=b.report,
        payment=b.payment,
        cancel_reason=b.cancel_reason,
        rating=b.rating,
        tickets=list(b.ticket_set.values("id", "state", "decision")),
        history=list(
            Event.objects.filter(resource=b.pk)
            .order_by("created")
            .values("action", "created")
        ),
    )


def cancel(b, state):
    b.reminder_set.all().delete()
    b.state = state
    b.closed = now()
    b.meeting = ""
    b.pin = ""
    Allocation.objects.filter(booking=b).delete()


def issue(b, a, reason):
    return Ticket.objects.create(
        booking=b,
        author=a,
        agent=Account.objects.filter(roles__contains=["support"], active=True).first(),
        reason=clean(reason, 500),
    )


def command(s, b, d):
    a = s.owner
    parent = s.role == "parent"
    x = d["action"]
    t = now()
    q = b.quote
    require(d["version"] == b.version, "Séance modifiée, actualisez.", 409)
    if b.state in OPEN:
        require(t < b.deadline, "Demande expirée.", 410)
    end = b.start + mins(q.price["duration"])

    def allowed(test):
        require(test, "Action indisponible.", 409)

    if x == "accept":
        allowed((parent and b.state == ALT) or (not parent and b.state == WAIT))
        list(
            Account.objects.select_for_update()
            .filter(pk__in=[b.tutor_id, q.parent_id])
            .order_by("id")
        )
        Child.objects.select_for_update().get(pk=b.child_id)
        require(q.parent.active and b.tutor.active and d.get("arrivalConfirmed"))
        recheck(q, b.start, b.pk)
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
        b.cancel_reason = clean(d["reason"])
        cancel(b, "Annulée")
    elif x == "depart":
        allowed(not parent and b.state == OK)
        b.state = WAY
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
        b.closed = t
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
        require(d["rating"] in range(1, 6))
        b.rating = d["rating"]
        b.review = clean(d["text"], 400)
    elif x in ["dispute", "absence", "block"]:
        if x == "absence":
            allowed(b.state in [OK, HERE] and t >= b.start + mins(15))
        if x == "block":
            Block.objects.get_or_create(owner=a, target=b.tutor if parent else q.parent)
        issue(b, a, d["reason"])
    elif x == "message":
        allowed(
            not banned(a, b.tutor if parent else q.parent)
            and (not b.closed or t < b.closed + mins(90 * 1440))
        )
        Message.objects.create(booking=b, sender=a, text=clean(d["text"], 1500))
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
        and b.start - mins(60) <= now() < b.start + mins(b.quote.price["duration"]),
        "Adresse indisponible hors rendez-vous.",
        403,
    )
    audit(s.owner, "Lecture du rendez-vous", b)
    return open_box(b.meeting)
