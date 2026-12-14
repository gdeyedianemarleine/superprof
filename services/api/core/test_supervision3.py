"""Recette indépendante des droits, du catalogue et du journal avec données fictives."""

from datetime import timedelta
from urllib.parse import urlencode
from uuid import uuid4

from django.core.cache import cache
from django.test import Client, TransactionTestCase
from .common import digest
from django.utils.timezone import now

from . import test_supervision as baseline
from .models import Account, Allocation, Booking, Event, Session


class Supervision3(TransactionTestCase):
    request = baseline.Supervision.request
    connect = baseline.Supervision.connect
    quote_data = baseline.Supervision.quote_data
    reserve = baseline.Supervision.reserve
    act = baseline.Supervision.act

    def setUp(self):
        baseline.Supervision.setUp(self)

    def admin_subject(self):
        admin = self.connect(7, "admin")
        subjects = self.request(admin, "admin/subjects")
        row = next(x for x in subjects if x["title"] == self.filters["subject"])
        return admin, "admin/subjects/" + row["id"], row["version"]

    def test_catalogue_preserves_confirmed_lesson(self):
        admin, path, version = self.admin_subject()
        self.reserve(planned=True)
        self.act(self.t, "accept", arrivalConfirmed=True)
        frozen = self.request(self.p, "bookings")[0]
        waiting = self.quote_data()
        quote = self.request(self.p, "quotes", waiting)
        command = dict(version=version, active=False)
        changed = self.request(admin, path, command)
        self.assertIs(changed["active"], False)
        self.request(admin, path, dict(version=version, active=True), 409)
        self.assertNotIn(
            self.filters["subject"], self.request(self.p, "me")["subjects"]
        )
        self.assertEqual(
            self.request(self.p, "searches/" + waiting["search"])["items"], []
        )
        self.request(
            self.p, "bookings", dict(child=self.child["id"], quote=quote["id"]), 409
        )
        self.request(
            self.t,
            "me/offers",
            dict(
                subject=self.filters["subject"],
                grade="4e",
                area="Cocody",
                durations=[60],
                radius=2000,
                hourly=3000,
                travel=500,
            ),
            404,
            method="PUT",
        )
        self.assertEqual(self.request(self.p, "bookings")[0], frozen)
        self.assertEqual(Booking.objects.count(), 1)
        self.assertEqual(Allocation.objects.exclude(reserved=None).count(), 1)
        self.request(admin, path, dict(version=changed["version"], active=True))
        self.assertEqual(
            len(self.request(self.p, "searches", self.filters)["items"]), 1
        )

    def test_staff_separation(self):
        admin, path, version = self.admin_subject()
        for actor in [
            self.t,
            self.p,
            self.connect(2, "verifier"),
            self.connect(3, "support"),
        ]:
            self.request(actor, "admin/audit", status=403)
            self.request(actor, "admin/subjects", status=403)
            self.request(actor, path, dict(version=version, active=False), 403)
        self.request(admin, path, dict(version=version, active="false"), 422)
        self.request(admin, "admin/audit?date=2025-02-29", status=422)
        self.request(admin, "admin/audit?agent=invalid", status=422)

    def test_staff_journal_is_minimal_and_filtered(self):
        admin, path, version = self.admin_subject()
        actor = Account.objects.get(roles=["admin"])
        self.request(admin, path, dict(version=version, active=False))
        event = Event.objects.filter(actor=actor).latest("created")
        day = event.created.date()
        data = self.request(admin, "admin/audit")
        self.assertTrue(data["items"])
        item = data["items"][0]
        self.assertEqual(set(item), {"created", "operation", "agent"})
        marker = "Objectif scolaire privé, code confidentiel"
        actor.name = actor.phone
        actor.save(update_fields=["name"])
        Event.objects.create(actor=actor, action=marker, resource=uuid4())
        self.reserve_marker(actor, event.action)
        snapshot = self.request(admin, "admin/audit")
        self.assertNotIn(marker, str(snapshot))
        self.assertNotIn(actor.phone, str(snapshot))
        self.assertNotIn(str(event.resource), str(snapshot))
        filters = dict(
            date=day.isoformat(), agent=str(actor.pk), operation=item["operation"]
        )

        def lookup(**changes):
            return self.request(admin, "admin/audit?" + urlencode(filters | changes))[
                "items"
            ]

        self.assertEqual(lookup(), [item])
        self.assertEqual(lookup(date=(day - timedelta(days=1)).isoformat()), [])

    def reserve_marker(self, actor, action):
        """Une ligne d'un autre agent, puis une ligne du même agent deux jours plus tôt."""
        verifier = Account.objects.get(roles=["verifier"])
        Event.objects.create(actor=verifier, action=action, resource=uuid4())
        row = Event.objects.create(actor=actor, action=action, resource=uuid4())
        Event.objects.filter(pk=row.pk).update(created=row.created - timedelta(days=2))

    def ordinary_session(self, owner):
        # Établir deux sessions indépendantes sans partager le cache de SMS des autres lots.
        token = uuid4().hex
        client = Client()
        client.cookies["minprof"] = token
        session = Session.objects.create(
            owner=owner,
            digest=digest(token),
            role="parent",
            expires=now() + timedelta(minutes=30),
        )
        return client, session

    def setup_phone(self):
        old = "+22501" + str(uuid4().int % 10**8).zfill(8)
        new = "+22505" + str(uuid4().int % 10**8).zfill(8)
        owner = Account.objects.create(phone=old, roles=["parent"], name="Compte QA")
        client, session = self.ordinary_session(owner)
        other, _ = self.ordinary_session(owner)
        challenge = self.request(client, "me/phone/challenge", dict(phone=new[4:]))
        data = {k: challenge[k] for k in ("id", "oldCode", "newCode")}
        return owner, new, client, session, other, data

    def test_phone_change_keeps_identity(self):
        owner, new, client, session, other, data = self.setup_phone()
        old = owner.phone
        child = self.request(
            client, "household/learners", dict(nickname="Filo", grade="3e")
        )
        self.request(other, "me/phone", data, 422)
        for phone in (old, new):
            cache.set("otp" + digest(phone), digest("654321"), 300)
        outcome = self.request(client, "me/phone", data)
        self.assertIsNotNone(cache.get("notice:" + digest(old)))
        for phone in (old, new):
            self.assertIsNone(cache.get("otp" + digest(phone)))
        self.assertIs(outcome["changed"], True)
        self.assertIs(outcome["simulatedNotice"], True)
        self.assertEqual(outcome["revoked"], 1)
        owner.refresh_from_db()
        self.assertEqual(owner.phone, new)
        self.assertEqual(Session.objects.get(owner=owner).pk, session.pk)
        self.assertEqual(
            self.request(client, "household/learners")[0]["id"], child["id"]
        )
        self.request(other, "me", status=401)
        for marker in [old, new, data["oldCode"], data["newCode"]]:
            self.assertNotIn(marker, str(outcome))
            self.assertNotIn(
                marker,
                str(
                    list(
                        Event.objects.filter(actor=owner).values_list(
                            "action", flat=True
                        )
                    )
                ),
            )
        self.request(client, "me/phone", data, 422)

    def test_phone_requires_two_codes(self):
        owner, new, client, session, other, data = self.setup_phone()
        for field in ["newCode", "oldCode"]:
            bad = f"{(int(data[field])+1)%1000000:06}"
            self.request(client, "me/phone", dict(data, **{field: bad}), 422)
        owner.refresh_from_db()
        self.assertNotEqual(owner.phone, new)
        self.assertEqual(Session.objects.filter(owner=owner).count(), 2)
        self.request(other, "me")
        self.request(self.p, "me/phone/challenge", dict(phone=new), 403)

    def test_phone_conflict_after_challenge_is_atomic(self):
        owner, new, client, session, other, data = self.setup_phone()
        old = owner.phone
        concurrent = Account.objects.create(
            phone=new, name="Inscription concurrente", roles=["parent"]
        )
        conflict = self.request(client, "me/phone", data, 409)
        self.assertEqual(conflict["message"], "Numéro indisponible.")
        owner.refresh_from_db()
        concurrent.refresh_from_db()
        self.assertEqual(owner.phone, old)
        self.assertEqual(concurrent.phone, new)
        self.request(other, "me")
        self.assertIsNone(cache.get("notice:" + digest(old)))
        self.assertFalse(Event.objects.filter(actor=owner).exists())
