from django.db import models

from .models import Account, Entity


class CurriculumEntry(Entity):
    identity = models.CharField(max_length=64, unique=True)
    kind = models.CharField(max_length=12)
    published = models.BooleanField(default=False)


class CurriculumRevision(Entity):
    entry = models.ForeignKey(CurriculumEntry, on_delete=models.PROTECT)
    editor = models.ForeignKey(Account, on_delete=models.PROTECT, related_name="+")
    subject = models.ForeignKey(
        "core.Subject", on_delete=models.PROTECT, null=True, related_name="+"
    )
    title = models.CharField(max_length=120)
    year = models.CharField(max_length=9)
    published = models.BooleanField()
    checked = models.BooleanField()
    details = models.JSONField()
    agreement = models.TextField(default="")

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["entry", "version"], name="unique_curriculum_revision"
            )
        ]
