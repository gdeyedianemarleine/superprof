from copy import copy
from datetime import timedelta
from uuid import uuid4

from django.test import TransactionTestCase

from . import tests
from .common import now
from .models import Account, Booking, Child, Event
from .profile_facts import activity_rates


class ProfileFactsTests(TransactionTestCase):
    search = tests.Pilot.search
    reserve = tests.Pilot.reserve

    def setUp(self):
        tests.Pilot.setUp(self)

    def test_only_declared_numeric_fields_from_published_profile(self):
        root = "me/professional"
        fields = tests.api(self.teacher, root)["fields"] | dict(
            title="Sciences", presentation="Soutien", methods="Exercices",
            years=0, degree="Intitulé confidentiel",
        )
        for version, published in enumerate([False, True, False]):
            tests.api(
                self.teacher, root,
                dict(fields=fields, version=version, published=published), method="put",
            )
            items = self.search()["items"]
            self.assertNotIn("Intitulé confidentiel", str(items))
            if published:
                self.assertEqual(
                    items[0]["qualifications"], {"degreeListed": True, "years": 0}
                )
            else:
                self.assertNotIn("qualifications", items[0])

    def test_rates_require_distinct_families_and_verified_events(self):
        self.reserve()
        template = Booking.objects.get()
        Account.objects.filter(pk=template.tutor_id).update(fixture=False)
        stamp = now()
        families = [Account.objects.create(phone=str(uuid4())) for _ in range(3)]
        self.assertEqual(activity_rates(template.tutor_id, stamp), {})
        for i, index in enumerate([0, 1, 0, 1, 0, 2]):
            parent = families[index]
            child = Child.objects.create(owner=parent)
            quote = copy(template.quote)
            quote.pk = uuid4()
            quote.parent = parent
            quote.learner = child
            quote.save(force_insert=True)
            start = stamp - timedelta(days=i+1)
            booking = Booking.objects.create(
                tutor=template.tutor, child=child, quote=quote, start=start,
                deadline=start, state="Terminée", closed=start + timedelta(hours=1),
            )
            Booking.objects.filter(pk=booking.pk).update(created=start - timedelta(hours=1))
            for action, minutes in [("accept", -20), ("arrive", i % 2), ("start", 4)]:
                event = Event.objects.create(resource=booking.pk, actor=template.tutor, action=action)
                Event.objects.filter(pk=event.pk).update(created=start + timedelta(minutes=minutes))
            if i < 5:
                self.assertEqual(activity_rates(template.tutor_id, stamp), {})
        self.assertEqual(
            activity_rates(template.tutor_id, stamp), dict(punctuality=50, response=100)
        )
        Event.objects.filter(resource=booking.pk, action="start").delete()
        Event.objects.filter(resource=booking.pk, action="accept").update(actor=parent)
        self.assertEqual(activity_rates(template.tutor_id, stamp), dict(response=83))
        self.assertEqual(activity_rates(template.tutor_id, stamp + timedelta(days=91)), {})
