from celery import Celery
from .lessons import *

app = Celery("minprof", broker=settings.REDIS)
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
    ).delete()
    for reminder in Reminder.objects.select_for_update().filter(due__lte=t):
        b = reminder.booking
        if b.state in BEFORE + [CHECK]:
            if reminder.label == "Revue assistance":
                ticket = issue(b, b.quote.parent, "Bilan sans réponse depuis 48 h")
                audit(None, reminder.label, ticket, ticket.agent)
            audit(None, reminder.label, b, reminder.recipient)
        reminder.delete()
