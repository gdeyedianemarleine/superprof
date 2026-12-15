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

    def test_class_archive_and_stale_update(self):
        from .models import GradeChange

        tests.Pilot.setUp(self)
        child = api(self.p, "household/learners")[0]
        url = "household/learners/" + child["id"]
        changes = url + "/grades"
        self.assertEqual(api(self.p, changes)["items"], [])
        edit = dict(
            nickname=child["nickname"],
            goal="",
            grade="CM1" if child["grade"] != "CM1" else "CM2",
            previous_grade=child["grade"],
        )
        api(self.p, url, edit, method="put")
        api(self.p, url, edit, 409, method="put")
        api(self.p, url, dict(edit, previous_grade=edit["grade"]), method="put")
        api(self.other, changes, status=404)
        api(self.teacher, changes, status=403)
        api(self.p, changes + "?page=0", status=422)
        result = api(self.p, changes)
        self.assertEqual(len(result["items"]), 1)
        item = result["items"][0]
        self.assertEqual(item["previous"], child["grade"])
        self.assertEqual(item["grade"], edit["grade"])
        self.assertNotIn('"grade"', GradeChange.objects.get().encrypted)
