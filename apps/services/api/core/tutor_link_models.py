"""Autorisation distincte pour le partage public du catalogue de cours."""

from django.db import models


class TutorLink(models.Model):
    tutor = models.OneToOneField(
        "core.Account", primary_key=True, on_delete=models.CASCADE
    )
    version = models.PositiveIntegerField(default=0)
    fingerprint = models.CharField(max_length=64, unique=True, null=True)
    encrypted = models.TextField(default="")
