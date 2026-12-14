"""Analyse locale des formats réels. Seul le transport vers clamd est simulé."""

import base64
from io import BytesIO
import os
from unittest.mock import patch

from django.test import SimpleTestCase, TransactionTestCase
from PIL import Image
from pypdf import PdfWriter
from pypdf.generic import DecodedStreamObject, DictionaryObject, NameObject

from . import material_scan, test_materials as base
from .common import Failure
from .material_models import Material
from .models import Booking


def image(kind="png", gps=False):
    buffer = BytesIO()
    obj = Image.new("RGB", (40, 30), "green")
    tags = Image.Exif()
    tags[315] = "Auteur privé"
    if gps:
        tags[34853] = {1: "N"}
    obj.save(buffer, format="JPEG" if kind == "jpg" else "PNG", exif=tags)
    return buffer.getvalue()


def document(encrypted=False, attachment=False, count=1, contact=False):
    writer = PdfWriter()
    for _ in range(count):
        writer.add_blank_page(width=210, height=297)
    writer.add_metadata({"/Author": "Confidentiel"})
    if contact:
        stream = DecodedStreamObject()
        stream.set_data(b"BT /F1 12 Tf 10 50 Td (Contact 07 12 34 56 78) Tj ET")
        font = DictionaryObject(
            {
                NameObject("/Type"): NameObject("/Font"),
                NameObject("/Subtype"): NameObject("/Type1"),
                NameObject("/BaseFont"): NameObject("/Helvetica"),
            }
        )
        page = writer.pages[0]
        page[NameObject("/Resources")] = DictionaryObject(
            {NameObject("/Font"): DictionaryObject({NameObject("/F1"): font})}
        )
        page[NameObject("/Contents")] = stream
    if encrypted:
        writer.encrypt("test")
    if attachment:
        writer.add_attachment("annexe.txt", b"Annexe")
    buf = BytesIO()
    writer.write(buf)
    return buf.getvalue()


def upload(blob, kind):
    return dict(
        title="Exercices", format=kind, base64=base64.b64encode(blob).decode("ascii")
    )


class ScannerProtocol(SimpleTestCase):
    def setUp(self):
        self.enterContext(
            patch.dict(
                os.environ,
                {"MINPROF_CLAMAV_HOST": "127.0.0.1", "MINPROF_CLAMAV_PORT": "3310"},
            )
        )
        self.socket = self.enterContext(patch("core.material_scan.socket.socket"))
        self.conn = self.socket.return_value.__enter__.return_value

    def test_stream_exact_reply(self):
        self.conn.recv.side_effect = [b"stream: O", b"K\x00"]
        material_scan.scan(b"ABC")
        self.conn.connect.assert_called_once_with(("127.0.0.1", 3310))
        self.conn.sendall.assert_called_once_with(
            b"zINSTREAM\x00\x00\x00\x00\x03ABC\x00\x00\x00\x00"
        )

    def test_refuse_ambiguous_and_unreachable(self):
        for reply, status in [
            (b"stream: Eicar-Test-Signature FOUND\x00", 422),
            (b"stream: OK", 503),
            (b"stream: OK\x00ERROR", 503),
            (b"UNKNOWN COMMAND\x00", 503),
            (b"", 503),
        ]:
            self.conn.recv.side_effect = [reply, b""]
            with self.assertRaises(Failure) as error:
                material_scan.scan(b"cours")
            self.assertEqual(error.exception.status, status)
        self.conn.connect.side_effect = TimeoutError
        with self.assertRaises(Failure) as error:
            material_scan.scan(b"cours")
        self.assertEqual(error.exception.status, 503)

    def test_no_public_connection(self):
        for host in ("", "8.8.8.8", "169.254.169.254", "::1"):
            with patch.dict(os.environ, MINPROF_CLAMAV_HOST=host):
                with self.assertRaises(Failure):
                    material_scan.scan(b"cours")
        with patch(
            "core.material_scan.socket.getaddrinfo",
            return_value=[
                (None, None, None, None, ("10.1.2.3", 3310)),
                (None, None, None, None, ("8.8.8.8", 3310)),
            ],
        ):
            with self.assertRaises(Failure):
                material_scan.scan(b"cours")
        self.socket.assert_not_called()


class BinaryMaterials(TransactionTestCase):
    request = base.Materials.request
    connect = base.Materials.connect
    reserve = base.Materials.reserve
    quote_data = base.Materials.quote_data
    act = base.Materials.act

    def setUp(self):
        base.Materials.setUp(self)
        base.Materials.confirm(self)
        self.enterContext(
            patch.dict(
                os.environ,
                {"MINPROF_CLAMAV_HOST": "127.0.0.1", "MINPROF_CLAMAV_PORT": "3310"},
            )
        )

    def test_closed_without_service_text_still_works(self):
        with patch.dict(os.environ, MINPROF_CLAMAV_HOST=""):
            self.assertFalse(self.request(self.p, self.route)["binary_enabled"])
            self.request(self.t, self.route, upload(image(), "png"), 503)
            self.assertFalse(Material.objects.exists())
            self.request(self.t, self.route, self.data)
        self.assertEqual(Material.objects.count(), 1)

    def test_reencoded_files_with_private_one_time_access(self):
        self.assertTrue(self.request(self.p, self.route)["binary_enabled"])
        with patch("core.material_scan.scan") as scan:
            for kind in ["png", "jpg", "pdf"]:
                raw = document() if kind == "pdf" else image(kind)
                payload = upload(raw, kind)
                item = self.request(self.t, self.route, payload)
                self.assertEqual(scan.call_count, 2)
                scan.assert_any_call(raw)
                self.assertEqual(item, self.request(self.t, self.route, payload))
                scan.reset_mock()
                latest = self.request(self.p, self.route)["items"][0]
                self.assertEqual(latest["format"], kind)
                path = "materials/" + item["id"]
                self.request(self.other, path + "/access", {}, 404)
                token = self.request(self.p, path + "/access", {})["access_token"]
                grant = dict(token=token)
                self.request(self.t, path + "/download", grant, 403)
                response = self.request(self.p, path + "/download", grant)
                self.request(self.p, path + "/download", grant, 403)
                body = base64.b64decode(response["base64"])
                self.assertEqual(latest["size"], len(body))
                self.assertEqual(response["filename"], f"fiche-{item['id']}.{kind}")
                self.assertNotIn(b"Confidentiel", body)
                if kind != "pdf":
                    with Image.open(BytesIO(body)) as obj:
                        self.assertFalse(obj.getexif())
                self.assertNotIn(
                    payload["base64"], Material.objects.get(pk=item["id"]).body
                )

    def test_refuse_doubtful_content(self):
        with patch("core.material_scan.scan"):
            for raw, kind in [
                (image(), "pdf"),
                (b"%PDF-invalide", "pdf"),
                (image() + b"extra", "png"),
                (image("jpg", gps=True), "jpg"),
                (document(encrypted=True), "pdf"),
                (document(contact=True), "pdf"),
                (document(attachment=True), "pdf"),
                (document(count=21), "pdf"),
                (b"x" * 1048577, "png"),
                (image(), "svg"),
            ]:
                self.request(self.t, self.route, upload(raw, kind), 422)
            self.request(
                self.t, self.route, dict(title="Test", format="pdf", base64="???"), 422
            )
        self.assertFalse(Material.objects.exists())

    def test_refuse_if_final_scan_fails(self):
        with patch(
            "core.material_scan.scan",
            side_effect=[None, Failure("Analyse indisponible", 503)],
        ):
            self.request(self.t, self.route, upload(image(), "png"), 503)
        self.assertFalse(Material.objects.exists())

    def test_recheck_before_save(self):
        def cancel(*args):
            Booking.objects.filter(pk=self.b.pk).update(state="Annulée")

        with patch("core.material_scan.scan", side_effect=cancel):
            self.request(self.t, self.route, upload(image(), "png"), 409)
        self.assertFalse(Material.objects.exists())
