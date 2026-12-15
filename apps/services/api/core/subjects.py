"""Catalogue scolaire partagé entre l’import et l’administration."""

import unicodedata

from django.db import connection, transaction

from .common import require
from .models import Subject
from .public_text import clean_public


def title(value):
    value = clean_public(value, 80)
    name = unicodedata.normalize("NFC", " ".join(value.split()))
    require(
        len(name) >= 2
        and name[0].isalpha()
        and all(c.isalpha() or c in " -'’&()" for c in name),
        "Utilisez le nom de la matière, sans coordonnées ni chiffres.",
    )
    return name


def key(name):
    return "".join(
        c for c in unicodedata.normalize("NFKD", name.casefold()) if c.isalnum()
    )


@transaction.atomic
def add_subjects(values):
    names = [title(v) for v in values]
    # Sérialiser les deux chemins de création, y compris sur un catalogue vide.
    # Le verrou PostgreSQL est libéré à la fin de la transaction.
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_advisory_xact_lock(77142015)")
    existing = {key(name) for name in Subject.objects.values_list("title", flat=True)}
    pending = []
    for name in names:
        normalized = key(name)
        if normalized not in existing:
            pending.append(Subject(title=name))
            existing.add(normalized)
    return Subject.objects.bulk_create(pending)
