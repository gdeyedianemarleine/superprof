"""Le propriétaire du favori est celui du lieu existant."""

from django.db import models


class HomeFavorite(models.Model):
    home = models.OneToOneField("core.Home", primary_key=True, on_delete=models.CASCADE)
    version = models.PositiveIntegerField(default=0)
    enabled = models.BooleanField(default=False)
