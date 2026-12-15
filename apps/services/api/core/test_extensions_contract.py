from django.test import SimpleTestCase

from .contract import NEW_OPERATIONS, READ_FILTERS


class ExtensionContractTests(SimpleTestCase):
    def test_role_scopes_and_public_endpoints(self):
        paths = self.client.get("/openapi.json").json()["paths"]
        for route, method in NEW_OPERATIONS:
            with self.subTest(route=route, method=method):
                operation = paths["/api/v1/" + route][method]
                if route in {"public/cms", "public/contact", "public/subjects", "public/tutor"}:
                    self.assertEqual(operation["security"], [])
                else:
                    self.assertNotIn("security", operation)
                self.assertIn("403", operation["responses"])
                self.assertIn("422", operation["responses"])
                if method in {"post", "put"}:
                    self.assertTrue(operation["requestBody"]["required"])
                queries = {
                    x["name"]: x for x in operation["parameters"] if x["in"] == "query"
                }
                if method == "get":
                    self.assertEqual(set(queries), set(READ_FILTERS.get(route, {})))
                if route == "me/budget" and method == "put":
                    self.assertTrue(queries["month"]["required"])
