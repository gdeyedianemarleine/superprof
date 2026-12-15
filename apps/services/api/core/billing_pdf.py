"""Pièce de paiement non fiscale, sans nom, téléphone ni identifiant marchand."""

from datetime import UTC


def render(item):
    credit = item["kind"] == "credit"
    title = "Avoir" if credit else "Reçu de paiement"
    amount = f'{item["amount"]:,} F CFA'.replace(",", " ")
    rows = [
        ("Numéro", item["number"]),
        (
            "Enregistré le",
            item["created"].astimezone(UTC).strftime("%d/%m/%Y à %H:%M GMT"),
        ),
        (
            "Prestation",
            "Abonnement" if item["source"] == "subscription" else "Cours à domicile",
        ),
        ("Moyen de paiement initial", item["method"].upper()),
    ]
    if credit:
        rows.append(("Reçu d’origine", item["original"]))

    return document(
        title, rows, "Montant remboursé" if credit else "Montant encaissé", amount
    )


def document(title, rows, label_amount, amount):
    ink = ".08 .18 .26"
    green = "0 .40 .34"
    ops = ["0 .40 .34 rg 0 720 595 122 re f", ".85 .95 .91 rg 40 286 515 96 re f"]

    def text(x, y, value, size=12, color=ink, bold=False):
        encoded = value.encode("cp1252", "replace").hex()
        font = "B" if bold else "F"
        ops.append(f"BT {color} rg /{font} {size} Tf {x} {y} Td <{encoded}> Tj ET")

    text(42, 789, "MINPROF", 22, "1 1 1", True)
    text(42, 755, "Côte d’Ivoire   /   Justificatif non fiscal", 13, "1 1 1")
    text(42, 657, title, 25, green, True)
    for i, (label, value) in enumerate(rows):
        y = 598 - i * 46
        text(42, y, label)
        text(221, y, value, 11, ink, True)
        ops.append(f".84 .89 .88 RG 42 {y-14} m 550 {y-14} l S")
    text(60, 352, label_amount, 13, green)
    text(60, 312, amount, 23, green, True)
    text(42, 224, "Ce document atteste un mouvement de fonds enregistré par MINPROF.")
    text(42, 200, "Il ne remplace pas une facture normalisée.")
    text(
        42, 72, "Document privé   /   Conservez-le dans un espace sécurisé.", 10, green
    )
    stream = "\n".join(ops) + "\n"
    objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F 4 0 R /B 5 0 R >> >> /Contents 6 0 R >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>",
        f"<< /Length {len(stream)} >>\nstream\n{stream}endstream",
    ]
    out = bytearray(b"%PDF-1.4\n")
    offsets = ["0000000000 65535 f "]
    for i, obj in enumerate(objects, 1):
        offsets.append(f"{len(out):010} 00000 n ")
        out.extend(f"{i} 0 obj\n{obj}\nendobj\n".encode("ascii"))
    pos = len(out)
    size = len(offsets)
    table = "\n".join(offsets)
    out.extend(
        f"xref\n0 {size}\n{table}\ntrailer\n<< /Size {size} /Root 1 0 R >>\nstartxref\n{pos}\n%%EOF\n".encode()
    )
    return bytes(out)
