from django.test import TransactionTestCase
from . import tests
from .tests import api


class LearnerUpdate(TransactionTestCase):
    def test_only_parent_owner_can_change_grade(self):
        tests.Pilot.setUp(self)
        learner = api(self.p, "household/learners")[0]
        url = "household/learners/" + learner["id"]
        edit = dict(nickname=learner["nickname"], grade="2nde", goal="Algèbre")
        api(self.other, url, edit, 404, method="put")
        api(self.teacher, url, edit, 403, method="put")
        api(self.p, url, edit | {"grade": ""}, 422, method="put")
        api(self.p, url, edit | {"owner": "x"}, 422, method="put")
        self.assertEqual(api(self.p, "household/learners")[0], learner)
        api(self.p, url, edit, method="put")
        self.assertIn(learner | edit, api(self.p, "household/learners"))
