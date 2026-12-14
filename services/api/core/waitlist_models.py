"""Alerte ponctuelle liée au foyer, indépendante de la session de recherche."""

from uuid import uuid4

from django.db import models


class WaitEntry(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    home = models.ForeignKey("core.Home", on_delete=models.CASCADE)
    filters = models.JSONField()
    expires = models.DateTimeField(db_index=True)
    next_check = models.DateTimeField(db_index=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["home", "filters"], name="unique_home_alert"
            )
        ]
