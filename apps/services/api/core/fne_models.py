"""Liens privés vers les pièces fiscales rattachées au registre de paiement."""

from django.db import models
from .models import Entity


class FiscalLink(Entity):
    number = models.CharField(max_length=26, unique=True)
    amount = models.PositiveBigIntegerField()
    reference_hash = models.CharField(max_length=64, unique=True)
    url_hash = models.CharField(max_length=64, unique=True)
    encrypted = models.TextField()
