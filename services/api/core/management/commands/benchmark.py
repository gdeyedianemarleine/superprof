"""Micro-mesure sans commit de la présélection avec des points fictifs."""

import statistics, time
from django.core.management.base import BaseCommand
from django.db import transaction
from core.geo import *


class Command(BaseCommand):
    @transaction.atomic
    def handle(self, **options):
        require(settings.ENV == "test")
        t = now()
        a = Account.objects.get(name="Mariam K.", fixture=True)
        h = a.home_set.first()
        subject = Subject.objects.get(title="Physique-chimie")
        users = Account.objects.bulk_create(
            [
                Account(
                    phone="fake" + str(i),
                    roles=["teacher"],
                    approved=True,
                    fixture=True,
                    calendar={str(j): [[0, 1440]] for j in range(7)},
                )
                for i in range(1000)
            ]
        )
        sessions = Session.objects.bulk_create(
            [
                Session(
                    owner=u,
                    digest=digest(u.phone),
                    expires=t + mins(60),
                    role="teacher",
                )
                for u in users
            ]
        )
        Presence.objects.bulk_create(
            [
                Presence(
                    tutor=s.owner,
                    session=s,
                    point=Point(-3.99 + i / 50000, 5.35, srid=4326),
                    accuracy=10,
                    measured=t,
                    expires=t + sec(90),
                    end=t + mins(60),
                )
                for i, s in enumerate(sessions)
            ]
        )
        Offer.objects.bulk_create(
            [
                Offer(
                    tutor=u,
                    area=h.area,
                    grade="3e",
                    subject=subject,
                    hourly=3000,
                    travel=500,
                    radius=5000,
                    durations=[90],
                )
                for u in users
            ]
        )
        stats = []
        for _ in range(30):
            begin = time.perf_counter()
            items = candidates(
                a,
                h,
                dict(
                    radius=5000,
                    grade="3e",
                    subject=subject.title,
                    duration=90,
                    budget=5000,
                ),
                t + mins(45),
                t,
            )
            assert len(items) >= 1000
            stats.append((time.perf_counter() - begin) * 1000)
        print(
            f"30 recherches séquentielles, {len(items)} candidats, médiane {statistics.median(stats):.1f} ms, p95 {sorted(stats)[28]:.1f} ms"
        )
        transaction.set_rollback(True)
