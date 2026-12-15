from django.db import models
from .models import Entity


class HomeworkRevision(Entity):
    """Chaque action ajoute une version chiffrée sans modifier le rapport de séance."""

    booking = models.ForeignKey("Booking", on_delete=models.CASCADE)
    state = models.CharField(max_length=12)
    due = models.DateField()
    payload = models.TextField()

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["booking", "version"], name="homework_version"
            )
        ]
