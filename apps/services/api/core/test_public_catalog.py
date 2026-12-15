from django.test import TransactionTestCase, Client
from . import tests
from .models import Offer, Account


class PublicCatalogTests(TransactionTestCase):
    def test_E152_anonymous_aggregate(self):
        tests.Pilot.setUp(self)
        client = Client()
        route = "public/subjects"
        self.assertEqual(tests.api(client, route)["items"], [])
        offer = Offer.objects.filter(active=True, tutor__approved=True).first()
        tutor = offer.tutor
        Account.objects.filter(pk=tutor.pk).update(fixture=False)
        data = tests.api(client, route + "?grade=" + offer.grade)
        self.assertTrue(data["items"])
        for item in data["items"]:
            self.assertEqual(set(item), {"subject", "multiple"})
            self.assertFalse(item["multiple"])
        self.assertNotIn(tutor.phone, str(data))
        self.assertNotIn(str(tutor.pk), str(data))
        for query in ("page=0", "area=unknown", "q=a&q=b", "gps=1", "grade="):
            tests.api(client, route + "?" + query, status=422)
        Account.objects.filter(pk=tutor.pk).update(active=False)
        self.assertEqual(tests.api(client, route)["items"], [])
        Account.objects.filter(pk=tutor.pk).update(active=True, approved=False)
        self.assertEqual(tests.api(client, route)["items"], [])
