"""Activation explicite et statistiques sans données d’entrée ni brouillons."""

from django.db import models


class AdvisorPolicy(models.Model):
    role = models.CharField(max_length=10, primary_key=True)
    enabled = models.BooleanField(default=False)
    version = models.PositiveIntegerField(default=0)


class AdvisorUsage(models.Model):
    id = models.BigAutoField(primary_key=True)
    day = models.DateField(db_index=True)
    role = models.CharField(max_length=10)
    calls = models.PositiveBigIntegerField(default=0)
    failures = models.PositiveBigIntegerField(default=0)
    tokens = models.PositiveBigIntegerField(default=0)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["day", "role"], name="one_advisor_total_per_day_role"
            )
        ]
