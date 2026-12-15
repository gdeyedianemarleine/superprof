from . import coverage
from .monitoring import heartbeat
from .ticket_assignment import assign_tickets
from . import privacy, verification
from . import message_cases, review_replies
from .moderation import assign_pending
from .pedagogy import LABEL as FOLLOWUP_LABEL
from celery import Celery
from .lessons import *

app = Celery("minprof", broker=settings.REDIS)
if settings.REDIS.startswith("rediss://"):
    import ssl

    app.conf.broker_use_ssl = {
        "ssl_cert_reqs": ssl.CERT_REQUIRED,
        "ssl_check_hostname": True,
    }
if settings.CITY_CODE != "abidjan":
    app.conf.task_default_queue = "minprof-" + settings.CITY_CODE
    app.conf.broker_transport_options = {
        "global_keyprefix": "minprof-" + settings.CITY_CODE + ":"
    }
app.conf.beat_schedule = {"cleanup": {"task": "core.tasks.cleanup", "schedule": 30.0}}
from django.db import transaction


@app.task
@transaction.atomic
def cleanup():
    t = now()
    Presence.objects.filter(Q(expires__lte=t) | Q(end__lte=t)).delete()
    Search.objects.filter(expires__lte=t).delete()
    Session.objects.filter(expires__lte=t).delete()
    for b in Booking.objects.select_for_update().filter(
        state__in=OPEN, deadline__lte=t
    ):
        cancel(b, "Expirée")
        b.version += 1
        b.save()
        audit(None, b.state, b, b.quote.parent)
    closed = Booking.objects.filter(closed__lt=t - mins(1440)).exclude(
        ticket__state__in=["Ouvert", "En cours", "Recours"]
    )
    closed.update(meeting="")
    Message.objects.filter(
        booking__in=closed, booking__closed__lt=t - mins(90 * 1440)
    ).exclude(moderation__state__in=["Signalé", "Réexamen", "Masqué"]).delete()
    for reminder in Reminder.objects.select_for_update().filter(due__lte=t):
        b = reminder.booking
        if banned(b.quote.parent, b.tutor):
            reminder.delete()
            continue
        if reminder.label == FOLLOWUP_LABEL:
            if (
                b.state == DONE
                and b.followup_reminder
                and not b.followup_result
                and b.followup_at == reminder.due
                and reminder.recipient_id == b.quote.parent_id
                and reminder.recipient.active
            ):
                audit(None, FOLLOWUP_LABEL, b, reminder.recipient)
        elif b.state in BEFORE + [CHECK]:
            if reminder.label == "Revue assistance":
                ticket = issue(b, b.quote.parent, "Bilan sans réponse depuis 48 h")
                audit(None, reminder.label, ticket, ticket.agent)
            audit(None, reminder.label, b, reminder.recipient)
        reminder.delete()

    assign_pending()
    message_cases.assign_pending()
    review_replies.assign_pending()
    assign_tickets()
    privacy.assign_pending()
    verification.reassign_pending()
    coverage.cleanup()
    transaction.on_commit(heartbeat)


@app.task
def renew_subscriptions():
    from .renewal import process_due

    from django.core.cache import cache
    from .monitoring import RENEWAL_RUN

    summary = process_due()
    cache.set(RENEWAL_RUN, summary, timeout=720)
    if summary["failed"]:
        raise RuntimeError(
            "Échec partiel des renouvellements, reprise au cycle suivant."
        )
    return summary


app.conf.beat_schedule["renewals"] = {
    "task": "core.tasks.renew_subscriptions",
    "schedule": 300.0,
}


@app.task
def check_payments():
    from .checkout import reconcile
    from .paid_plans import reconcile as reconcile_plans

    reconcile()
    reconcile_plans()


app.conf.beat_schedule["jeko"] = {"task": "core.tasks.check_payments", "schedule": 15.0}


@app.task
def check_availability():
    from .waitlist import poll

    poll()


app.conf.beat_schedule["waitlist"] = {
    "task": "core.tasks.check_availability",
    "schedule": 30.0,
}


@app.task
def notify_subscriptions():
    from .expiry_alerts import process_alerts

    summary = process_alerts()
    if summary["failed"]:
        raise RuntimeError("Rappels incomplets, reprise au prochain passage.")
    return summary


app.conf.beat_schedule["subscription-alerts"] = {
    "task": "core.tasks.notify_subscriptions",
    "schedule": 900.0,
}


@app.task
def retry_inbox():
    from .common import dispatch_inbox
    from .models import InboxDelivery

    due = InboxDelivery.objects.filter(due__lte=now()).order_by("due", "event_id")
    for event_id in list(due.values_list("event_id", flat=True)[:100]):
        dispatch_inbox(event_id)


app.conf.beat_schedule["inbox-retry"] = {
    "task": "core.tasks.retry_inbox",
    "schedule": 30.0,
}
