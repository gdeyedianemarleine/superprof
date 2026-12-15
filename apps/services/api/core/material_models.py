"""Fiches de cours privées. Le titre et le texte sont chiffrés séparément."""

from uuid import uuid4

from django.db import models


class Material(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    created = models.DateTimeField(auto_now_add=True)
    booking = models.ForeignKey(
        "core.Booking", on_delete=models.CASCADE, related_name="materials"
    )
    title = models.TextField()
    body = models.TextField()
    size = models.PositiveIntegerField()
    fingerprint = models.CharField(max_length=64)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=("booking", "fingerprint"), name="unique_lesson_material"
            )
        ]
