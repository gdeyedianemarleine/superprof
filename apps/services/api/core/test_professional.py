from django.test import TransactionTestCase
from . import tests
from .models import Account
from .professional_models import ProfessionalProfile


class ProfessionalTests(TransactionTestCase):
    search = tests.Pilot.search
    route = "me/professional"

    def setUp(self):
        tests.Pilot.setUp(self)
        result = self.search()
        self.profile = (
            f"searches/{result['id']}/profile?offer={result['items'][0]['id']}"
        )
        data = tests.api(self.teacher, self.route)
        self.fields = data["fields"] | dict(
            title="Sciences",
            presentation="Soutien scolaire",
            methods="Exercices",
            years=0,
        )
        self.update = dict(fields=self.fields, version=0, published=False)

    def test_R031_visibility_and_concurrency(self):
        tests.api(self.p, self.route, status=403)
        tests.api(self.teacher, self.route, self.update, method="put")
        self.assertNotIn(
            "Soutien scolaire", ProfessionalProfile.objects.get().encrypted
        )
        self.assertNotIn("professional", tests.api(self.p, self.profile))
        tests.api(self.teacher, self.route, self.update, 409, method="put")
        published = tests.api(
            self.teacher,
            self.route,
            self.update | dict(version=1, published=True),
            method="put",
        )
        self.assertEqual(published["completion"], 44)
        self.assertEqual(tests.api(self.p, self.profile)["professional"], self.fields)
        tests.api(self.other, self.profile, status=404)
        tests.api(self.teacher, self.route, self.update | dict(version=2), method="put")
        self.assertNotIn("professional", tests.api(self.p, self.profile))

    def test_R016_approval_and_contact(self):
        for field in [
            dict(title="moi@mail.ci"),
            dict(years=True),
            dict(title="07000", methods="00000"),
            dict(cv="non"),
        ]:
            tests.api(
                self.teacher,
                self.route,
                self.update | dict(fields=self.fields | field),
                422,
                method="put",
            )
        Account.objects.filter(name="Awa K.").update(approved=False)
        tests.api(
            self.teacher,
            self.route,
            self.update | dict(published=True),
            403,
            method="put",
        )
        tests.api(self.teacher, self.route, self.update, method="put")
