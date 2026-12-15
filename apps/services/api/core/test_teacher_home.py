from types import SimpleNamespace
from django.test import SimpleTestCase
from .lessons import learner_ref, OK, WAIT, ALT, REVIEW, DONE


class TeacherPrivacyTest(SimpleTestCase):
    def test_ref_is_limited_to_accepted_lessons_and_teacher(self):
        lesson = SimpleNamespace(child_id="child-a", tutor_id="teacher-a", state=OK)
        key = learner_ref(lesson, "teacher", False)
        self.assertRegex(key, r"^[a-f0-9]{64}$")
        self.assertIsNone(learner_ref(lesson, "parent", False))
        self.assertIsNone(learner_ref(lesson, "teacher", True))
        for state in (WAIT, ALT, REVIEW, "Annulée"):
            lesson.state = state
            self.assertIsNone(learner_ref(lesson, "teacher", False))
        lesson.state = DONE
        self.assertEqual(key, learner_ref(lesson, "teacher", False))
        lesson.child_id = "child-b"
        self.assertNotEqual(key, learner_ref(lesson, "teacher", False))
        lesson.child_id = "child-a"
        lesson.tutor_id = "teacher-b"
        self.assertNotEqual(key, learner_ref(lesson, "teacher", False))
