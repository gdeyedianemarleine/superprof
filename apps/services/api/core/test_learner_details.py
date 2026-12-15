from django.test import TransactionTestCase

from . import tests
from .learner_models import LearnerDetails
from .tests import api


class FamilyDetails(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)
        self.child = api(self.p, "household/learners")[0]
        self.url = "household/learners/" + self.child["id"] + "/details"

    def test_private_profile(self):
        empty = api(self.p, self.url)
        fields = empty["fields"] | dict(
            age=12, school="École privée", first_name="Albert"
        )
        payload = dict(version=0, fields=fields)
        for client, code in [
            (self.other, 404),
            (self.teacher, 403),
            (tests.login(7, "admin"), 403),
        ]:
            api(client, self.url, status=code)
            api(client, self.url, payload, code, method="put")
        for bad in [
            {"age": True},
            {"age": -1},
            {"school": 8},
            {"level": "a" * 61},
            {"owner": "x"},
        ]:
            api(
                self.p, self.url, payload | dict(fields=fields | bad), 422, method="put"
            )
        self.assertEqual(api(self.p, self.url, payload, method="put"), dict(version=1))
        api(self.p, self.url, payload, 409, method="put")
        self.assertEqual(api(self.p, self.url)["fields"], fields)
        self.assertEqual(api(self.p, "household/learners")[0], self.child)
        record = LearnerDetails.objects.get(child_id=self.child["id"])
        self.assertNotIn("Albert", record.encrypted + str(record.history))
        api(self.p, self.url, dict(version=1, fields=empty["fields"]), method="put")
        self.assertEqual(api(self.p, self.url)["fields"], empty["fields"])

    def test_history(self):
        fields = api(self.p, self.url)["fields"]
        for v in range(11):
            api(
                self.p,
                self.url,
                dict(version=v, fields=fields | dict(goals=str(v))),
                method="put",
            )
        api(self.p, self.url + "?page=0", status=422)
        result = api(self.p, self.url + "?page=2")
        self.assertEqual(result["pages"], 2)
        self.assertEqual(result["history"][0]["changed"], ["goals"])
        self.assertEqual(result["history"][0]["version"], 1)
