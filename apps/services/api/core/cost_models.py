"""Journal d'exploitation en XOF. Une référence annulée reste réservée."""

from django.db import models
from .models import Entity

MAX_COST = 999_999_999_999
KINDS = ("charge", "tax", "expense")
REASONS = ("mistake", "duplicate", "corrected")


class CostEntry(Entity):
    day = models.DateField(db_index=True)
    amount = models.PositiveBigIntegerField()
    kind = models.CharField(max_length=8)
    reference_hash = models.CharField(max_length=64, unique=True)
    encrypted = models.TextField()
    voided = models.DateTimeField(null=True)
    reason = models.CharField(max_length=10, default="")

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=models.Q(amount__gte=1, amount__lte=MAX_COST),
                name="cost_range",
            ),
            models.CheckConstraint(
                condition=models.Q(kind__in=KINDS), name="cost_kind"
            ),
            models.CheckConstraint(
                condition=models.Q(voided__isnull=True, reason="")
                | models.Q(voided__isnull=False, reason__in=REASONS),
                name="cost_void",
            ),
        ]


class CostProjection(Entity):
    month = models.DateField(unique=True)
    amount = models.PositiveBigIntegerField()
    updated = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=models.Q(month__day=1, amount__lte=MAX_COST),
                name="cost_projection_range",
            ),
        ]
