"""Export limité aux agrégats affichés. Aucune formule, URL ou donnée de contact."""

from io import BytesIO
from xml.sax.saxutils import escape
from zipfile import ZIP_DEFLATED, ZipFile


def rows(data):
    yield ("Période à Abidjan", data["start"], data["end"])
    yield ("Comparaison", data["previousStart"], data["previousEnd"])
    yield ("Actualisation UTC", data["updated"][:19].replace("T", " "))
    for key, label in (
        ("registered", "Inscrits"),
        ("tutors", "Répétiteurs actifs"),
        ("available", "Disponibles"),
        ("parents", "Parents actifs"),
    ):
        yield (label, data["live"][key])
    yield ("CA sur commissions vérifiées (XOF)", "Jour", "Mois", "Année")
    yield ("Au " + data["end"], *(data["revenue"][k] for k in ("day", "month", "year")))
    yield ("Indicateur", "Période", "Précédente")
    for key, label in (
        ("registrations", "Inscriptions"),
        ("pupils", "Élèves accompagnés"),
        ("reserved", "Cours réservés"),
        ("completed", "Cours terminés"),
        ("cancelled", "Cours annulés"),
        ("conversion", "Devis convertis (%)"),
        ("retention", "Familles revenues (%)"),
        ("reviews", "Avis publics"),
        ("satisfaction", "Satisfaction sur 5"),
        ("commissions", "Commissions encaissées (XOF)"),
    ):
        yield (label, data["current"][key], data["previous"][key])
    yield ("Répétiteurs", "Cours terminés", "Note sur 5")
    for item in data["tutors"]:
        yield (item["label"], item["count"], item["rating"])
    for key, title in (("subjects", "Matières"), ("areas", "Communes")):
        yield (title, "Recherches publiables")
        for item in data[key]:
            yield (item["label"], item["count"])
    yield ("Jours avec commissions", "Montant (XOF)")
    for item in data["series"]:
        yield (item["day"], item["amount"])


def spreadsheet(lines):
    # Le type inlineStr garantit qu'un libellé tel que "=..." reste du texte.
    def cell(value):
        if isinstance(value, (int, float)):
            return f"<c><v>{value}</v></c>"
        text = escape("".join(ch for ch in value if ch.isprintable()))
        return f'<c t="inlineStr"><is><t>{text}</t></is></c>'

    body = "".join("<row>" + "".join(map(cell, line)) + "</row>" for line in lines)
    out = BytesIO()
    office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    sheet = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    mime = "application/vnd.openxmlformats-officedocument.spreadsheetml"
    with ZipFile(out, "w", ZIP_DEFLATED) as archive:
        archive.writestr(
            "[Content_Types].xml",
            f"""
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Override PartName="/xl/workbook.xml" ContentType="{mime}.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{mime}.worksheet+xml"/>
</Types>""",
        )
        for path, rel, target in (
            ("_rels/.rels", "officeDocument", "xl/workbook.xml"),
            ("xl/_rels/workbook.xml.rels", "worksheet", "worksheets/sheet1.xml"),
        ):
            archive.writestr(
                path,
                f"""
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="{office}/{rel}" Target="{target}"/>
</Relationships>""",
            )
        archive.writestr(
            "xl/workbook.xml",
            f"""
<workbook xmlns="{sheet}" xmlns:r="{office}">
<sheets><sheet name="Pilotage" sheetId="1" r:id="rId1"/></sheets>
</workbook>""",
        )
        archive.writestr(
            "xl/worksheets/sheet1.xml",
            f"""
<worksheet xmlns="{sheet}"><cols>
<col min="1" max="1" width="60" customWidth="1"/>
<col min="2" max="4" width="25" customWidth="1"/>
</cols><sheetData>{body}</sheetData></worksheet>""",
        )
    return out.getvalue()


def pdf(lines, *, school=False):
    title = "Resultats scolaires" if school else "Pilotage"
    pages = [lines[i : i + 45] for i in range(0, len(lines), 45)]
    children = " ".join(f"{4 + 2*i} 0 R" for i in range(len(pages)))
    objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        f"<< /Type /Pages /Count {len(pages)} /Kids [{children}] >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
    ]
    for number, page in enumerate(pages, 1):
        ops = f"BT /F 14 Tf 34 801 Td (MINPROF   /   {title}   /   {number}) Tj ET\n"
        for y, line in enumerate(page):
            for x, value in zip((34, 270, 389, 492), line):
                # Chaîne hexadécimale PDF pour ne jamais interpréter de commande.
                text = str(value).encode("cp1252", "replace").hex()
                ops += f"BT /F 9 Tf {x} {770-16*y} Td <{text}> Tj ET\n"
        objects += [
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] "
            f"/Resources << /Font << /F 3 0 R >> >> /Contents {len(objects)+2} 0 R >>",
            f"<< /Length {len(ops)} >>\nstream\n{ops}endstream",
        ]
    result = bytearray(b"%PDF-1.4\n")
    offsets = ["0000000000 65535 f "]
    for number, obj in enumerate(objects, 1):
        offsets.append(f"{len(result):010} 00000 n ")
        result.extend(f"{number} 0 obj\n{obj}\nendobj\n".encode())
    pos = len(result)
    size = len(offsets)
    table = "\n".join(offsets)
    result.extend(
        f"xref\n0 {size}\n{table}\ntrailer\n<< /Size {size} /Root 1 0 R >>\nstartxref\n{pos}\n%%EOF\n".encode()
    )
    return bytes(result)


def export(data, fmt):
    lines = [tuple("-" if x is None else x for x in line) for line in rows(data)]
    return pdf(lines) if fmt == "pdf" else spreadsheet(lines)
