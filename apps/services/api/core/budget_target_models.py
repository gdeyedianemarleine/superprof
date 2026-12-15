"""Objectifs mensuels des commissions de la plateforme en XOF."""

from django.db import models
from .models import Entity


class BudgetTarget(Entity):
    month = models.DateField(unique=True)
    amount = models.PositiveBigIntegerField()
    updated = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=models.Q(month__day=1), name="target_start_month"
            ),
            models.CheckConstraint(
                condition=models.Q(amount__gte=0, amount__lte=999_999_999_999),
                name="target_amount_range",
            ),
        ]
