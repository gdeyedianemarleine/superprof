from django.core.management.base import BaseCommand
from core.geo import *
from django.db import transaction


class Command(BaseCommand):
    @transaction.atomic
    def handle(self, **kwargs):
        require(settings.TESTING)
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


def test_landmark(confirmed, landmark, area, instructions):
    require(settings.TESTING)
    # Exemple autonome. Ne jamais présenter ces repères comme des lieux géocodés.
    refs = {
        "cocody-marche": ("Cocody", -3.99, 5.35, "Marché du quartier"),
        "cocody-place": ("Cocody", -3.994, 5.353, "Place du quartier"),
        "angre-marche": ("Angré", -3.98, 5.401, "Marché du quartier"),
        "angre-place": ("Angré", -3.984, 5.404, "Place du quartier"),
    }
    require(
        confirmed and landmark in refs and refs[landmark][0] == area,
        "Confirmez le repère de votre quartier.",
    )
    _, lon, lat, label = refs[landmark]
    origin = Point(lon, lat, srid=4326)
    instructions = f"{label} (fictif) · {clean(instructions)}"
    return origin, instructions
