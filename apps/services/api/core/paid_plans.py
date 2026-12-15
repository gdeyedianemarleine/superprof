"""Paiement ponctuel d'un devis. Aucun débit à l'expiration de la formule."""

from datetime import timedelta
from django.db import transaction
from . import jeko, sms
from .common import audit, limit, now, one, require
from .models import Account, Enrollment, Session
from .plan_models import PlanPayment
from .plans import check_version

ROUTES = {"me/plans/<uuid:id>/payment": "POST"}


def response(item, payment):
    # L'URL est reconstruite sur l'hôte de paiement fixe après validation Jèko.
    link = ""
    if payment.state == "pending" and payment.request_id and item.expires > now():
        link = "https://pay.jeko.africa/pay_request/pr/" + str(payment.request_id)
    return dict(status=payment.state, redirect=link, version=item.version)


def advance(row, owner_id, result):
    # Aucun verrou SQL pendant l'appel. Une création interrompue reste en
    # contrôle manuel. Seule une consultation peut être répétée.
    args = ("plan-" + row.pk.hex, row.amount, row.method)
    create = row.request_id is None
    try:
        data = (
            jeko.create(*args) if create else jeko.retrieve(str(row.request_id), *args)
        )
    except jeko.JekoError:
        if create:
            audit(None, "Création Jèko abonnement à contrôler", row)
        return

    with transaction.atomic():
        actor = Account.objects.select_for_update().get(pk=owner_id)
        item = Enrollment.objects.select_for_update().get(pk=row.enrollment_id)
        current = PlanPayment.objects.select_for_update().get(pk=row.pk)
        if (current.state, current.next_check) != (row.state, row.next_check):
            result.update(response(item, current))
            return
        stamp = now()
        current.request_id = data["id"]
        current.next_check = stamp + timedelta(seconds=max(30, data["retry_after"]))
        if (
            item.owner_id != owner_id
            or not actor.active
            or actor.fixture
            or "parent" not in actor.roles
            or item.cancelled
            or item.mode != "quote"
            or current.amount != item.quote
            or current.amount != row.amount
            or current.method != row.method
        ):
            current.state = "review"
            audit(None, "Abonnement à contrôler", current)
        elif data["status"] == "success" and not create:
            current.state = "paid"
            current.paid_at = stamp
            item.mode = "paid"
            item.expires = stamp + timedelta(days=item.revision.terms["days"])
            item.version += 1
            item.save(update_fields=["mode", "expires", "version"])
            audit(None, "Abonnement confirmé par Jèko", item, actor)
        elif data["status"] == "error":
            current.state = "failed"
            audit(None, "Échec du paiement de la formule", item, actor)
        else:
            current.state = "pending"
        current.save()
        result.update(response(item, current))


def handle(r, p, id, s, d):
    require(
        s.role == "parent" and s.sms_verified and not s.owner.fixture,
        "Connexion par SMS requise.",
        403,
    )
    require(not r.query_params and d.get("action") in ("start", "check"))
    start = d["action"] == "start"
    require(
        set(d)
        == (
            {"action", "version", "amount", "method"}
            if start
            else {"action", "version"}
        )
    )
    require(type(d["version"]) is int)
    require(
        jeko.configured() and sms.gateway_configured(), "Passerelle indisponible.", 503
    )
    limit("plan-payment:" + str(s.owner_id), 40, 600)
    owner = one(
        Account.objects.select_for_update(),
        pk=s.owner_id,
        active=True,
        fixture=False,
        roles__contains=["parent"],
    )
    stamp = now()
    require(
        Session.objects.filter(
            pk=s.pk, owner=owner, role="parent", sms_verified=True, expires__gt=stamp
        ).exists(),
        "Reconnectez-vous.",
        401,
    )
    item = one(Enrollment.objects.select_for_update(), owner=owner, pk=id)
    if start:
        require(d["method"] in jeko.payment_methods() and type(d["amount"]) is int)
        require(d["amount"] == item.quote > 0, "Montant modifié.", 409)
    payment = PlanPayment.objects.select_for_update().filter(enrollment=item).first()
    if payment:
        require(
            not start or payment.method == d["method"], "Une demande existe déjà.", 409
        )
        if (
            payment.state == "paid"
            and item.mode == "paid"
            and d["version"] == item.version - 1
        ):
            return response(item, payment)
        check_version(item, d)
        if start or payment.state != "pending" or payment.next_check > stamp:
            return response(item, payment)
        payment.next_check = stamp + timedelta(seconds=30)
        payment.save(update_fields=["next_check"])
    else:
        require(start, "Aucune demande.", 404)
        check_version(item, d)
        require(
            item.mode == "quote" and item.expires > stamp and not item.cancelled,
            "Devis indisponible.",
            409,
        )
        # La réservation unique est durable avant le POST marchand. Après
        # coupure, ne jamais renvoyer un POST dont l'issue est inconnue.
        payment = PlanPayment.objects.create(
            enrollment=item, amount=item.quote, method=d["method"], next_check=stamp
        )
        audit(owner, "Demande de paiement de formule", item)
    result = response(item, payment)
    transaction.on_commit(lambda: advance(payment, owner.pk, result))
    return result


def reconcile():
    """Reprendre les vérifications si le parent a quitté la page de paiement."""
    if not jeko.configured():
        return
    due = PlanPayment.objects.filter(
        state="pending",
        request_id__isnull=False,
        next_check__lte=now(),
        enrollment__owner__fixture=False,
    ).order_by("next_check", "id")
    for pk in list(due.values_list("pk", flat=True)[:10]):
        with transaction.atomic():
            row = (
                due.select_for_update(of=("self",), skip_locked=True)
                .filter(pk=pk)
                .first()
            )
            if not row:
                continue
            row.next_check = now() + timedelta(seconds=60)
            row.save(update_fields=["next_check"])
            owner_id = row.enrollment.owner_id
            transaction.on_commit(
                lambda row=row, owner_id=owner_id: advance(row, owner_id, {})
            )
