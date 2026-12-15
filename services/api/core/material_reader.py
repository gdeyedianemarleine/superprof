"""Lecteur borné lancé par material_scan, sans accès au modèle Django."""

import base64
import io
import json
import resource
import sys

MAX = 1024 * 1024


def check(condition):
    if not condition:
        raise ValueError()


def image(data, kind):
    from PIL import Image, ImageOps

    expected = "JPEG" if kind == "jpg" else "PNG"
    check(
        data.endswith(
            b"\xff\xd9" if kind == "jpg" else b"\x00\x00\x00\x00IEND\xaeB\x60\x82"
        )
    )
    with Image.open(io.BytesIO(data), formats=[expected]) as img:
        check(img.width * img.height <= 8_000_000 and getattr(img, "n_frames", 1) == 1)
        img.verify()
    with Image.open(io.BytesIO(data), formats=[expected]) as img:
        check(not img.getexif().get(34853))
        clean = ImageOps.exif_transpose(img).convert("RGB" if kind == "jpg" else "RGBA")
        clean.info.clear()
        out = io.BytesIO()
        clean.save(out, format=expected, quality=90)
        return out.getvalue(), ""


def pdf(data):
    from pypdf import PdfReader, PdfWriter
    from pypdf.generic import IndirectObject

    check(data.rstrip().endswith(b"%%EOF"))
    reader = PdfReader(io.BytesIO(data), strict=True)
    check(not reader.is_encrypted and 0 < len(reader.pages) <= 20)
    # Parcourir les objets référencés, y compris les dictionnaires compressés.
    forbidden = {
        "/JS",
        "/JavaScript",
        "/OpenAction",
        "/AA",
        "/A",
        "/AcroForm",
        "/XFA",
        "/EmbeddedFiles",
        "/EF",
        "/AF",
        "/Launch",
        "/RichMedia",
        "/URI",
        "/Annots",
        "/Perms",
    }
    todo = [reader.trailer["/Root"]]
    seen = set()
    for _ in range(100_000):
        if not todo:
            break
        obj = todo.pop()
        if isinstance(obj, IndirectObject):
            key = (obj.idnum, obj.generation)
            if key in seen:
                continue
            seen.add(key)
            obj = obj.get_object()
        if isinstance(obj, dict):
            check(not forbidden.intersection(obj))
            # Seuls les dictionnaires de pages et le catalogue sont
            # reconstruits sans leurs métadonnées par le Writer.
            if obj.get("/Type") not in ("/Catalog", "/Page", "/Pages"):
                check("/Metadata" not in obj and "/PieceInfo" not in obj)
            if obj.get("/Subtype") == "/Image":
                check(0 < int(obj["/Width"]) * int(obj["/Height"]) <= 8_000_000)
                filters = obj.get("/Filter")
                if not isinstance(filters, list):
                    filters = [filters]
                if "/DCTDecode" in filters or "/DCT" in filters:
                    jpeg = obj.get_data()
                    check(
                        b"Exif\x00\x00" not in jpeg
                        and b"http://ns.adobe.com/xap/" not in jpeg
                    )
                check("/JPXDecode" not in filters)
            todo.extend(obj.values())
        elif isinstance(obj, list):
            todo.extend(obj)
    check(not todo)
    writer = PdfWriter()
    lines = []
    for page in reader.pages:
        lines.append(page.extract_text())
        writer.add_page(page, excluded_keys=["/Metadata", "/PieceInfo", "/Thumb"])
    text = "\n".join(lines)
    check(len(text) <= 65536)
    out = io.BytesIO()
    writer.write(out)
    return out.getvalue(), text


def main():
    resource.setrlimit(resource.RLIMIT_AS, (384 * MAX, 384 * MAX))
    resource.setrlimit(resource.RLIMIT_CPU, (2, 2))
    kind = sys.argv[1]
    limit = 2_000_000 if kind == "identity" else MAX
    data = sys.stdin.buffer.read(limit + 1)
    check(0 < len(data) <= limit)
    body, text = pdf(data) if kind in ("pdf", "identity") else image(data, kind)
    check(0 < len(body) <= limit)
    print(json.dumps(dict(base64=base64.b64encode(body).decode("ascii"), text=text)))


if __name__ == "__main__":
    try:
        main()
    except ImportError:
        sys.exit(3)
    except Exception:
        sys.exit(2)
