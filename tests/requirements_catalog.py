"""Contrôle hors ligne du suivi du cahier MONPROF IVOIRE."""

import csv
import json
import re
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


def catalog(filename):
    with (ROOT / "docs" / filename).open(encoding="utf-8", newline="") as handle:
        reader = csv.reader(handle)
        headers = next(reader)
        data = list(reader)
    if any(len(row) != len(headers) for row in data):
        raise ValueError(f"Colonnes incohérentes dans {filename}")
    return data


class Catalog(unittest.TestCase):
    def test_requirements_and_evidence(self):
        rows = catalog("exigences.csv")
        expected = [
            f"{role}{i:03}"
            for role, count in (("A", 275), ("R", 215), ("P", 225))
            for i in range(1, count + 1)
        ]
        self.assertCountEqual([row[0] for row in rows], expected)
        for key, label, state, scope, backend, flutter in rows:
            with self.subTest(id=key):
                self.assertTrue(label and state)
                if state == "Travaux à valider":
                    self.assertTrue(scope and (backend or flutter))
                for path in (backend, flutter):
                    if path:
                        self.assertTrue((ROOT / path).is_file(), path)

    def test_screens(self):
        rows = catalog("parcours.csv")
        self.assertCountEqual(
            [row[0] for row in rows], [f"E{i:03}" for i in range(1, 166)]
        )
        self.assertEqual(len({row[3] for row in rows}), len(rows))
        directory = ROOT / "apps/flutter/lib/features/account"
        source = "\n".join(
            (directory / name).read_text(encoding="utf-8")
            for name in ("destinations.dart", "public_pages.dart")
        )
        paths = set(re.findall(r"'(/[^']+)'", source))
        for key, role, title, path, status in rows:
            with self.subTest(id=key):
                self.assertTrue(role and title and path.startswith("/"))
                self.assertTrue(status.startswith("Lien vers"))
                self.assertIn(path, paths)

    def test_private_routes(self):
        contract = json.loads((ROOT / "docs/openapi.json").read_text())
        self.assertTrue(contract["security"])
        for path, methods in contract["paths"].items():
            if path.startswith(("/api/v1/public/", "/api/v1/auth/")):
                continue
            for method, operation in methods.items():
                with self.subTest(path=path, verb=method):
                    self.assertNotEqual(operation.get("security"), [])


if __name__ == "__main__":
    unittest.main()
