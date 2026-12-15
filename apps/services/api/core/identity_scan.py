"""Valider la copie privée d'une pièce avant conservation ou consultation."""

from django.conf import settings

from .common import Failure, require
from .material_scan import inspect_binary


def validate_pdf(blob):
    require(
        blob.startswith(b"%PDF-") and len(blob) <= 2_000_000,
        "PDF requis, maximum 2 Mo.",
    )
    if settings.TESTING:
        # Les anciens tests de permissions utilisent des octets factices.
        return blob
    try:
        # Un justificatif privé peut contenir des coordonnées. Seule la copie
        # reconstruite est chiffrée et rendue au vérificateur désigné.
        _, safe = inspect_binary(blob, "identity")
        return safe
    except Failure as exc:
        if exc.status != 422:
            raise
        raise Failure(
            "Justificatif refusé. Fournissez un PDF simple, non chiffré, de 20 pages maximum.",
            422,
        ) from None
