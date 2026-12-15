"""Short, closed-loop Django search test against a fresh throwaway database."""

import json
import math
import secrets
import statistics
import threading
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

from django.conf import settings
from django.contrib.gis.geos import Point
from django.core.management.base import BaseCommand, CommandError
from django.db import connection, connections
from django.test import Client

from core.common import digest, now, mins, sec
from core.models import Account, Home, Offer, Presence, Session, Subject

LEVELS = (1, 4, 8)
REQUESTS = 40
COUNT = 1000


def seed():
    subject = Subject.objects.create(title="Physique-chimie")
    teachers = Account.objects.bulk_create(
        [
            Account(
                phone=f"fictif-t-{i}",
                name=f"Prof {i}",
                fixture=True,
                roles=["teacher"],
                approved=True,
                calendar={str(j): [[0, 1440]] for j in range(7)},
            )
            for i in range(COUNT)
        ]
    )
    sessions = Session.objects.bulk_create(
        [
            Session(
                owner=u,
                role="teacher",
                expires=now() + mins(60),
                digest=digest(str(u.id)),
            )
            for u in teachers
        ]
    )
    Offer.objects.bulk_create(
        [
            Offer(
                tutor=u,
                subject=subject,
                grade="3e",
                area="Cocody",
                hourly=3000,
                travel=500,
                durations=[90],
                radius=5000,
            )
            for u in teachers
        ]
    )
    t = now()
    Presence.objects.bulk_create(
        [
            Presence(
                tutor_id=s.owner_id,
                session=s,
                point=Point(-3.99 + i / 50000, 5.35, srid=4326),
                accuracy=10,
                measured=t,
                expires=t + sec(90),
                end=t + mins(60),
                seq=1,
            )
            for i, s in enumerate(sessions)
        ]
    )
    with connection.cursor() as c:
        for table in ("core_account", "core_offer", "core_presence", "core_session"):
            c.execute("ANALYZE " + table)
    return [str(t.id) for t in teachers[:20]]


def family():
    token = secrets.token_urlsafe()
    parent = Account.objects.create(
        phone="fictif-p-" + uuid4().hex, roles=["parent"], fixture=True
    )
    Session.objects.create(
        owner=parent, role="parent", expires=now() + mins(60), digest=digest(token)
    )
    home = Home.objects.create(
        owner=parent,
        label="Maison",
        area="Cocody",
        confirmed=True,
        point=Point(-3.99, 5.35, srid=4326),
    )
    return token, dict(
        home=str(home.pk),
        grade="3e",
        subject="Physique-chimie",
        duration=90,
        budget=5000,
        radius=5000,
    )


def request(client, data, expected):
    try:
        response = client.post(
            "/api/v1/searches", data, content_type="application/json"
        )
        if response.status_code != 200:
            return str(response.status_code)
        rows = response.json()["items"]
        if len(rows) != 20 or any(
            row["price"]["total"] != 5000 or row["tutor"] != expected[i]
            for i, row in enumerate(rows)
        ):
            return "unexpected_results"
    except Exception as exc:
        return type(exc).__name__


def level(count, db, expected):
    families = [family() for _ in range(count)]
    t = now()
    Presence.objects.update(measured=t, expires=t + sec(90))
    starts = []
    gate = threading.Barrier(
        count, action=lambda: starts.append(time.perf_counter()), timeout=20
    )

    def run(pair):
        try:
            if connection.settings_dict["NAME"] != db:
                raise CommandError("Base incorrecte")
            token, data = pair
            client = Client(HTTP_AUTHORIZATION="Bearer " + token, HTTP_X_MINPROF="1")
            error = request(client, data, expected)
            if error:
                gate.abort()
                raise CommandError("Échauffement en échec " + error)
            gate.wait()
            timings = []
            failures = Counter()
            for _ in range(REQUESTS):
                before = time.perf_counter()
                error = request(client, data, expected)
                elapsed = (time.perf_counter() - before) * 1000
                if error:
                    failures[error] += 1
                else:
                    timings.append(elapsed)
            return timings, failures, time.perf_counter()
        finally:
            connections.close_all()

    with ThreadPoolExecutor(max_workers=count) as pool:
        results = list(pool.map(run, families))
    elapsed = max(end for _, _, end in results) - starts[0]
    values = sorted(v for times, _, _ in results for v in times)
    errors = sum((e for _, e, _ in results), Counter())
    return dict(
        clients=count,
        requests=count * REQUESTS,
        successes=len(values),
        errors=dict(errors),
        median_ms=round(statistics.median(values), 2) if values else None,
        p95_ms=round(values[math.ceil(0.95 * len(values)) - 1], 2) if values else None,
        elapsed_s=round(elapsed, 3),
        success_per_s=round(len(values) / elapsed, 2),
    )


class Command(BaseCommand):
    help = "Exécute trois paliers de recherches simultanées dans une base de test éphémère."
    requires_system_checks = []

    def handle(self, **options):
        original = connection.settings_dict["NAME"]
        if (
            settings.ENV != "test"
            or original != "minprof_loadpilot"
            or connection.settings_dict["HOST"] not in ("127.0.0.1", "localhost", "db")
        ):
            raise CommandError(
                "Utiliser MINPROF_ENV=test et DB_NAME=minprof_loadpilot sur la pile locale."
            )
        unique = "test_loadpilot_" + uuid4().hex
        previous = connection.settings_dict["TEST"]["NAME"]
        connection.settings_dict["TEST"]["NAME"] = unique
        try:
            connection.creation.create_test_db(
                verbosity=0, autoclobber=False, serialize=False
            )
            expected = seed()
            failures = 0
            for n in LEVELS:
                result = level(n, unique, expected)
                self.stdout.write(json.dumps(result))
                failures += sum(result["errors"].values())
            if failures:
                raise CommandError(f"{failures} recherches en échec")
        finally:
            if connection.settings_dict["NAME"] == unique:
                connection.creation.destroy_test_db(original, verbosity=0)
            connection.settings_dict["TEST"]["NAME"] = previous
