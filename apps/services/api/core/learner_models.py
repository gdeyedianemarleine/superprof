from django.db import models


class LearnerDetails(models.Model):
    child = models.OneToOneField(
        "core.Child", primary_key=True, on_delete=models.CASCADE
    )
    version = models.PositiveIntegerField(default=0)
    encrypted = models.TextField()
    history = models.JSONField(default=list)
