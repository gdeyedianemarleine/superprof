from django.test import SimpleTestCase
from drf_spectacular.validation import validate_schema
from jsonschema import Draft4Validator
from .pedagogy import LEVELS


class OpenApiTest(SimpleTestCase):
    def setUp(self):
        self.contract = self.client.get("/openapi.json").json()

    def test_valid_openapi_and_permissions(self):
        validate_schema(self.contract)
        self.assertEqual(
            self.contract["security"], [{"CookieSession": []}, {"MobileBearer": []}]
        )
        paths = self.contract["paths"]
        self.assertEqual(paths["/api/v1/auth/verify"]["post"]["security"], [])
        self.assertNotIn("security", paths["/api/v1/bookings"]["get"])
        params = paths["/api/v1/bookings"]["post"]["parameters"]
        self.assertTrue(
            {"X-Minprof", "Idempotency-Key"}
            <= {p["name"] for p in params if p["required"]}
        )
        op = paths["/api/v1/bookings/{id}/actions"]["post"]
        self.assertTrue(
            {"200", "401", "403", "404", "409", "410", "422", "429"}
            <= set(op["responses"])
        )
        self.assertEqual(
            op["requestBody"]["content"]["application/json"]["schema"]["$ref"],
            "#/components/schemas/BookingAction",
        )

    def test_quote_and_optional_exercise(self):
        models = self.contract["components"]["schemas"]
        quote = Draft4Validator(models["QuoteRequest"])
        data = {"search": "s", "offer": "o"}
        self.assertTrue(quote.is_valid(data))
        self.assertFalse(quote.is_valid(data | {"objective": "Conversion"}))
        self.assertTrue(
            quote.is_valid(data | {"objective": "Conversion", "child": "c"})
        )
        actions = Draft4Validator(models["BookingAction"])
        base = {
            "version": 3,
            "action": "report",
            "acquis": "Masse",
            "difficultés": "Unités",
            "devoirs": "Révision",
            "suite": "Exercice",
            "durée": "90",
        }
        self.assertTrue(actions.is_valid(base))
        self.assertFalse(actions.is_valid(base | {"observation": "seul"}))
        self.assertTrue(
            actions.is_valid(
                base | dict(observation="seul", exercise="Conversion", correction="kg")
            )
        )
        for level in LEVELS:
            self.assertTrue(
                actions.is_valid(dict(version=4, action="followup", result=level))
            )
        self.assertFalse(
            actions.is_valid(dict(version=4, action="followup", result="inconnu"))
        )
        self.assertTrue(
            actions.is_valid(dict(version=5, action="finish", reminder=False))
        )
        self.assertFalse(
            actions.is_valid(dict(version=5, action="finish", reminder="oui"))
        )
        self.assertNotIn("lat", models["Booking"]["properties"])
        self.assertNotIn("lon", models["Booking"]["properties"])
