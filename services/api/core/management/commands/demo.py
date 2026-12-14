from django.core.management.base import BaseCommand
from core.geo import *
from django.db import transaction


class Command(BaseCommand):
    @transaction.atomic
    def handle(self, **kwargs):
        require(settings.ENV in ["local", "test"])
        users = []
        for i, (name, role) in enumerate(
            zip(
                [
                    "Mariam K.",
                    "Awa K.",
                    "Yao D.",
                    "Inès B.",
                    "Fatou T.",
                    "Jean M.",
                    "Idriss D.",
                    "Aminata N.",
                ],
                [
                    "parent",
                    "teacher",
                    "verifier",
                    "support",
                    "parent",
                    "teacher",
                    "teacher",
                    "admin",
                ],
            )
        ):
            u, new = Account.objects.get_or_create(
                phone="+225070000000" + str(i),
                defaults=dict(name=name, roles=[role], fixture=True),
            )
            users.append(u)
            if not new:
                continue
            if role == "parent":
                Child.objects.create(
                    owner=u, nickname="Koffi" if not i else "Aya", grade="3e"
                )
                Home.objects.create(
                    owner=u,
                    label="Maison",
                    area=settings.CITY.first,
                    point=Point(*settings.CITY.centers[settings.CITY.first], srid=4326),
                    instructions=seal("Portail bleu fictif, près du marché"),
                    confirmed=True,
                )
            if role == "teacher":
                u.approved = True
                u.language = "Français"
                u.bio = {
                    1: "Professeure de sciences depuis 8 ans. Je prépare les élèves au BEPC avec des exercices progressifs.",
                    5: "Spécialiste du soutien en sciences et en mathématiques au collège.",
                    6: "Des expériences simples et des exercices guidés pour comprendre les sciences.",
                }[i]
                u.calendar = {str(k): [[0, 1440]] for k in range(7)}
                u.save()
                Consent.objects.create(owner=u, purpose="gps", granted=True)
                for title in ["Physique-chimie", "Mathématiques", "Français"]:
                    Offer.objects.create(
                        tutor=u,
                        subject=Subject.objects.get_or_create(title=title)[0],
                        grade="3e",
                        area=settings.CITY.first,
                        hourly=(3000 if i == 1 else 3500)
                        + (500 if title == "Mathématiques" else 0),
                        travel=500,
                        radius=10000,
                        durations=[60, 90, 120],
                    )
        Account.objects.filter(fixture=True, roles=["teacher"]).update(
            reviewer=users[2]
        )
