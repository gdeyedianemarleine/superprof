"""Compteurs agrégés, sans référence à une recherche, une adresse ou un compte."""

from django.db import models


class SearchCoverage(models.Model):
    id = models.BigAutoField(primary_key=True)
    day = models.DateField()
    fixture = models.BooleanField()
    area = models.CharField(max_length=100)
    subject = models.CharField(max_length=100)
    searches = models.PositiveBigIntegerField(default=0)
    empty = models.PositiveBigIntegerField(default=0)
    eligible = models.BooleanField(default=False)
    fingerprints = models.JSONField(default=list)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["fixture", "day", "area", "subject"],
                name="unique_daily_search_coverage",
            )
        ]
