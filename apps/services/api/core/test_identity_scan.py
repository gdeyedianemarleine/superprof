from unittest.mock import patch

from django.test import SimpleTestCase, override_settings

from .common import Failure
from .identity_scan import validate_pdf
from .test_material_scan import document


@override_settings(TESTING=False)
class IdentityScanTests(SimpleTestCase):
    @patch("core.material_scan.configuration", return_value=None)
    def test_no_scanner(self, _):
        with self.assertRaises(Failure) as error:
            validate_pdf(document())
        self.assertEqual(error.exception.status, 503)

    @patch("core.material_scan.scan")
    def test_reconstructed_private_pdf(self, scan):
        original = document(contact=True)
        copy = validate_pdf(original)
        self.assertTrue(copy.startswith(b"%PDF-"))
        self.assertNotIn(b"Confidentiel", copy)
        self.assertEqual(
            [call.args[0] for call in scan.call_args_list], [original, copy]
        )

    @patch("core.material_scan.scan")
    def test_reject_invalid(self, scan):
        for payload in (
            b"%PDF-invalide",
            document(attachment=True),
            document(encrypted=True),
            document(count=21),
            b"%PDF-" + bytes(2_000_000),
        ):
            with self.assertRaises(Failure) as error:
                validate_pdf(payload)
            self.assertEqual(error.exception.status, 422)
        self.assertEqual(scan.call_count, 4)

    @patch("core.material_scan.scan", side_effect=[None, Failure("Refus", 422)])
    def test_reject_after_rewrite(self, _):
        with self.assertRaises(Failure) as error:
            validate_pdf(document())
        self.assertEqual(error.exception.status, 422)
