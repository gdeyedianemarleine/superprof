"""Exceptions individuelles aux habilitations du rôle de l'agent."""

from django.db import models
from .models import Account


class StaffRestrictions(models.Model):
    owner = models.OneToOneField(
        Account, on_delete=models.CASCADE, primary_key=True, related_name="restrictions"
    )
    denied = models.JSONField(default=list)
