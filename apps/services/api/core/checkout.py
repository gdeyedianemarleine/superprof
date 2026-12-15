"""Demandes de règlement Jèko. La base est la file durable du worker."""

from django.db import transaction
from . import jeko, sms
from .common import audit, banned, mins, now, one, require, sec
from .models import Booking, Checkout, Session, Account, Event

ROUTES = {"payments/<uuid:id>/jeko": "GET POST", "payments/<uuid:id>/receipt": "GET"}


def receipt(b, checkout):
    # La date est celle de la confirmation serveur, jamais le retour navigateur.
    require(
        checkout
        and checkout.state == "success"
        and checkout.request_id
        and checkout.method in jeko.METHODS
        and checkout.amount == b.quote.price["total"]
        and checkout.amount > 0
        and b.state == "Terminée"
        and b.payment == "Confirmé par Jèko"
        and not b.tutor.fixture
        and not b.ticket_set.exclude(state="Clôturé").exists(),
        "Justificatif indisponible pour ce règlement.",
        409,
    )
    event = (
        Event.objects.filter(
            resource=b.pk,
            actor__isnull=True,
            recipient_id=b.quote.parent_id,
            action="Confirmé par Jèko",
        )
        .order_by("created")
        .first()
    )
    require(event, "Confirmation à vérifier auprès de l’assistance.", 409)
    return dict(
        reference="MP-" + checkout.pk.hex.upper(),
        confirmed_at=event.created,
        lesson_at=b.start,
        amount=checkout.amount,
        currency="XOF",
        method=checkout.method,
    )


def eligible(b):
    return (
        b.state == "Terminée"
        and not b.payment
        and not b.quote.parent.fixture
        and not b.tutor.fixture
        and b.tutor.active
        and b.quote.parent.active
        and not banned(b.tutor, b.quote.parent)
        and not b.ticket_set.exclude(state="Clôturé").exists()
    )


def allowed(s):
    return (
        s.role == "parent"
        and not s.owner.fixture
        and s.sms_verified
        and sms.gateway_configured()
        and jeko.configured()
    )


def handle(r, p, id, s, d):
    require(
        s.role == "parent" and s.sms_verified and not s.owner.fixture,
        "Connexion par SMS requise.",
        403,
    )
    account = one(
        Account.objects.select_for_update(), pk=s.owner_id, active=True, fixture=False
    )
    require(
        Session.objects.filter(
            pk=s.pk, owner=account, sms_verified=True, role="parent", expires__gt=now()
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    b = one(
        Booking.objects.select_for_update(of=("self",)).select_related(
            "quote__parent", "tutor"
        ),
        pk=id,
        quote__parent=s.owner,
    )
    require(not banned(s.owner, b.tutor), "Contact suspendu.", 403)
    checkout = Checkout.objects.filter(booking=b).first()
    if p.endswith("/receipt"):
        require(not d and not r.query_params)
        return receipt(b, checkout)
    if r.method == "POST":
        require(allowed(s), "Passerelle indisponible.", 503)
        require(
            set(d) == {"method", "version", "confirm"}
            and d["method"] in jeko.payment_methods()
            and type(d["version"]) is int
            and d["confirm"] is True
        )
        if checkout:
            require(checkout.method == d["method"], "Un règlement existe déjà.", 409)
        else:
            require(
                b.version == d["version"] and eligible(b),
                "Séance modifiée ou règlement indisponible.",
                409,
            )
            checkout = Checkout.objects.create(
                booking=b,
                method=d["method"],
                amount=b.quote.price["total"],
                next_check=now(),
            )
            b.version += 1
            b.save(update_fields=["version"])
            audit(s.owner, "Demande Jèko", b)
    require(checkout, "Aucune demande de paiement.", 404)
    link = (
        checkout.redirect
        if checkout.state == "pending" and allowed(s) and eligible(b)
        else ""
    )
    return dict(
        state=checkout.state,
        amount=checkout.amount,
        method=checkout.method,
        redirect=link,
    )


def advance(pk):
    # La réservation du travail est validée AVANT tout appel réseau.
    with transaction.atomic():
        row = (
            Checkout.objects.select_for_update(skip_locked=True)
            .filter(pk=pk, next_check__lte=now())
            .first()
        )
        if not row or row.state not in ("queued", "creating", "pending"):
            return
        if row.state == "creating":
            # Réponse perdue après POST. Ne jamais recréer automatiquement.
            row.state = "uncertain"
            row.save(update_fields=["state"])
            return
        create = row.state == "queued"
        if create:
            if (
                row.created + mins(15) < now()
                or row.method not in jeko.payment_methods()
                or not eligible(row.booking)
                or row.amount != row.booking.quote.price["total"]
            ):
                row.state = "cancelled"
                row.save(update_fields=["state"])
                return
            row.state = "creating"
        row.next_check = now() + mins(2)
        row.save(update_fields=["state", "next_check"])
    args = (str(pk), row.amount, row.method)
    try:
        response = (
            jeko.create(*args) if create else jeko.retrieve(str(row.request_id), *args)
        )
    except jeko.JekoError:
        if create:
            Checkout.objects.filter(pk=pk, state="creating").update(state="uncertain")
        return
    with transaction.atomic():
        b = Booking.objects.select_for_update().get(pk=row.booking_id)
        current = Checkout.objects.select_for_update().get(pk=pk)
        if current.state != row.state or current.next_check != row.next_check:
            return
        current.state = response["status"]
        current.request_id = response["id"]
        current.next_check = now() + sec(max(30, response.get("retry_after", 60)))
        if create:
            current.redirect = response["redirectUrl"]
        elif current.state != "pending":
            current.redirect = ""
            if current.state == "success":
                if eligible(b) and b.quote.price["total"] == current.amount:
                    b.payment = "Confirmé par Jèko"
                    b.version += 1
                    b.save(update_fields=["payment", "version"])
                    audit(None, b.payment, b, b.quote.parent)
                else:
                    current.state = "review"
                    audit(None, "Rapprochement Jèko à contrôler", b)
        current.save()
        if current.state == "success":
            from .family_budget import check_alert

            check_alert(b.quote.parent, now().date().replace(day=1))


def reconcile():
    if not jeko.configured():
        return
    due = Checkout.objects.filter(
        state__in=["queued", "creating", "pending"], next_check__lte=now()
    ).order_by("next_check")
    for pk in list(due.values_list("pk", flat=True)[:10]):
        advance(pk)
