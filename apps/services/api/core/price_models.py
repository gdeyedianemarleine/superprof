"""Historique privé des conditions au moment de l'enregistrement."""

from django.db import models
from .models import Entity


class PriceRevision(Entity):
    offer = models.ForeignKey("core.Offer", on_delete=models.CASCADE)
    subject = models.TextField()
    grade = models.TextField()
    area = models.TextField()
    kind = models.CharField(max_length=12)
    before = models.JSONField(null=True)
    after = models.JSONField()

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["offer", "version"], name="price_revision_per_offer"
            )
        ]
