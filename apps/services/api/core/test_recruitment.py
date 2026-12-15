from datetime import timedelta
from django.test import TransactionTestCase
from django.utils.timezone import localdate
from . import tests
from .common import now
from .models import Event
from .recruitment_models import CareerApplication, CareerPost
from .tests import api


class Recruitment(TransactionTestCase):
    def setUp(self):
        tests.Pilot.setUp(self)
        self.admin = tests.login(7, "admin")
        self.second = tests.login(5, "teacher")
        self.data = dict(
            kind="job",
            title="Enseignement",
            school="École",
            area="Cocody",
            subject="Français",
            qualification="Licence",
            description="Cours du soir",
            deadline=(localdate() + timedelta(days=7)).isoformat(),
            chapters=[],
        )

    def publish(self):
        row = api(self.admin, "careers", self.data)
        path = "careers/" + row["id"]
        self.assertEqual(api(self.teacher, "careers")["total"], 0)
        api(self.admin, path, dict(action="publish"))
        api(self.admin, path, dict(action="publish"), 409)
        return path

    def test_a207_a220_r201_r208(self):
        api(self.p, "careers", status=403)
        api(self.teacher, "careers", self.data, 403)
        api(self.admin, "careers", self.data | dict(title="a@example.com"), 422)
        api(self.teacher, "careers/subscription", dict(enabled=True))
        path = self.publish()
        self.assertEqual(
            Event.objects.filter(action="Nouvelle offre emploi ou formation").count(), 1
        )
        api(self.teacher, path, dict(action="favorite", enabled=True))
        self.assertEqual(
            api(
                self.teacher,
                "careers?favorites=1&area=Coco&qualification=lic&subject=Fran",
            )["total"],
            1,
        )
        self.assertEqual(api(self.second, "careers?favorites=1")["total"], 0)
        payload = dict(
            action="apply", years=4, diploma="Licence", cv="Professeur de lettres"
        )
        api(self.teacher, path, payload | dict(years=-1), 422)
        row = api(self.teacher, path, payload)
        self.assertEqual(api(self.teacher, path, payload)["id"], row["id"])
        self.assertNotIn(payload["cv"], CareerApplication.objects.get().cv)
        item = "career-applications/" + row["id"]
        api(self.second, item, dict(action="cv"), 404)
        api(self.teacher, item, dict(action="cv"), 403)
        self.assertEqual(api(self.admin, item, dict(action="cv"))["cv"], payload["cv"])
        result = api(self.admin, "career-applications?q=lettres&years=6")
        self.assertEqual(result["total"], 0)
        result = api(self.admin, "career-applications?q=Licence&diploma=lic&years=4")
        self.assertEqual(result["total"], 1)
        ref = result["items"][0]["candidate"]
        self.assertEqual(api(self.admin, f"career-applications?q={ref}")["total"], 1)
        self.assertNotIn("cv", result["items"][0])
        api(
            self.admin,
            item,
            dict(
                action="interview",
                version=1,
                interview=(now() + timedelta(days=1)).isoformat(),
            ),
        )
        api(self.admin, item, dict(action="accepted", version=1), 409)
        api(self.admin, item, dict(action="accepted", version=2))
        api(self.admin, path, dict(action="archive"))
        self.assertEqual(api(self.teacher, "careers")["total"], 0)
        self.assertEqual(
            api(self.teacher, "career-applications")["items"][0]["state"], "accepted"
        )
        api(self.second, path, payload, 404)

    def test_r209_r211(self):
        self.data.update(kind="course", chapters=["Lire", "Évaluer"])
        path = self.publish()
        item = (
            "career-applications/" + api(self.teacher, path, dict(action="apply"))["id"]
        )
        api(self.admin, item, dict(action="certify", version=1), 422)
        api(self.teacher, item, dict(action="advance", version=1))
        api(self.teacher, item, dict(action="advance", version=1), 409)
        api(self.teacher, item, dict(action="advance", version=2))
        api(self.teacher, item, dict(action="certify", version=3), 403)
        api(self.admin, item, dict(action="certify", version=3))
        self.assertTrue(
            api(self.teacher, "career-applications")["items"][0]["certified"]
        )
        CareerPost.objects.update(deadline=localdate() - timedelta(days=1))
        self.assertEqual(api(self.second, "careers")["total"], 0)
