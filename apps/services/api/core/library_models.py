from django.db import models
from .models import Entity, Account


class TeachingResource(Entity):
    owner = models.ForeignKey(Account, on_delete=models.CASCADE)
    kind = models.CharField(max_length=24)
    updated = models.DateTimeField(auto_now=True)
    metadata = models.TextField()
    statement = models.TextField()
    solution = models.TextField()

    class Meta:
        indexes = [
            models.Index(
                fields=["owner", "-updated", "-id"], name="library_owner_latest"
            )
        ]
