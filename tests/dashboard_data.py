"""Données fictives pour la recette Chromium dans une base de test dédiée."""

from uuid import uuid4
from django.core.management import call_command
from django.db import connection, transaction
from core.geo import cost
from core.common import now, mins, seal
from core.models import Booking, Quote, Home, Offer, Allocation


@transaction.atomic
def prepare():
    db = connection.settings_dict["NAME"]
    if (
        db not in ("minprof_ui9", "minprof_ui11", "minprof_ui12")
        or Booking.objects.exists()
    ):
        raise RuntimeError(
            "Utiliser une base de recette minprof_ui9, minprof_ui11 ou minprof_ui12 vide."
        )
    call_command("demo")
    home = Home.objects.get(owner__name="Mariam K.")
    child = home.owner.child_set.get()
    sessions = [
        (-10, "Terminée", "Réception confirmée", "Français"),
        (-7, "Terminée", "Déclaré payé", "Mathématiques"),
        (-3, "Terminée", "", "Physique-chimie"),
        (2, "En attente", "", "Français"),
        (1, "Confirmée", "", "Physique-chimie"),
    ]
    if db == "minprof_ui11":
        sessions = [
            (-10, "Terminée", "", "Physique-chimie"),
            (-3, "Terminée", "", "Physique-chimie"),
            (2, "Confirmée", "", "Physique-chimie"),
        ]
    for offset, state, payment, title in sessions:
        start = (now() + mins(offset * 1440)).replace(
            hour=15, minute=0, second=0, microsecond=0
        )
        offer = Offer.objects.get(tutor__name="Awa K.", subject__title=title)
        quote = Quote.objects.create(
            parent=home.owner,
            home=home,
            learner=child,
            offer=offer,
            origin=uuid4(),
            filters=dict(
                grade=child.grade,
                subject=title,
                duration=90,
                start=start.isoformat(),
                radius=5000,
                budget=10000,
            ),
            start=start,
            expires=now() + mins(5),
            price=cost(offer, 90),
        )
        done = state == "Terminée"
        b = Booking.objects.create(
            quote=quote,
            tutor=offer.tutor,
            child=child,
            start=start,
            state=state,
            deadline=now() + mins(180),
            closed=start + mins(90) if done else None,
            meeting=(
                ""
                if done
                else seal(dict(lat=5.35, lon=-3.99, instructions="Repère fictif"))
            ),
            payment=payment,
            report=(
                {
                    "acquis": "Identifier les trois états de la matière",
                    "difficultés": "Expliquer la condensation",
                    "devoirs": "Revoir le schéma",
                    "suite": "Étudier les changements d’état",
                    "durée": "90",
                }
                if offset == -3
                else {}
            ),
        )
        if done and db == "minprof_ui11":
            b.assessment = dict(
                score=12 if offset == -10 else 16,
                scale=20,
                comment=(
                    "Revoir la fusion et la solidification."
                    if offset == -10
                    else "Les changements d’état sont bien identifiés."
                ),
            )
            b.save(update_fields=["assessment"])
        if not done:
            Allocation.objects.create(
                booking=b,
                tutor=b.tutor,
                child=child,
                lesson=(start, start + mins(90)),
                reserved=(
                    (start - mins(10), start + mins(100))
                    if state == "Confirmée"
                    else None
                ),
            )


prepare()
