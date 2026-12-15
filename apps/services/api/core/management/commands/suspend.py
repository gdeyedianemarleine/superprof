from django.core.management.base import BaseCommand
from django.db import transaction
from core.lessons import *


class Command(BaseCommand):
    help = "Suspendre un compte local et transmettre ses engagements à l’assistance."

    def add_arguments(self, parser):
        parser.add_argument("account")

    @transaction.atomic
    def handle(self, account, **opts):
        user = Account.objects.select_for_update().get(pk=account)
        if not user.active:
            return
        user.active = False
        user.save()
        user.session_set.all().delete()
        audit(None, "Suspension", user)
        for b in Booking.objects.select_for_update(of=("self",)).filter(
            Q(tutor=user) | Q(quote__parent=user),
            state__in=OPEN + BEFORE + [RUN, CHECK],
        ):
            if b.state in OPEN:
                cancel(b, "Annulée")
            elif b.state in BEFORE:
                b.state = "En revue"
                b.meeting = ""
            b.version += 1
            b.save()
            ticket = issue(b, user, "Suspension en cours de prise en charge")
            audit(None, "Suspension", ticket, ticket.agent)
            audit(
                None,
                "Revue assistance",
                b,
                b.quote.parent if user == b.tutor else b.tutor,
            )
