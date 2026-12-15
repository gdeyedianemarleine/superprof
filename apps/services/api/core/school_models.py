from django.db import models
from .models import Entity


class SchoolRecord(Entity):
    """Append-only family assessments and tutor addenda to validated reports."""

    child = models.ForeignKey("Child", on_delete=models.CASCADE)
    booking = models.ForeignKey("Booking", null=True, on_delete=models.CASCADE)
    author = models.ForeignKey("Account", on_delete=models.CASCADE)
    day = models.DateField()
    token = models.CharField(max_length=40)
    payload = models.TextField()

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["author", "token"], name="school_record_once"
            )
        ]
        indexes = [models.Index(fields=["child", "day"], name="school_child_day")]
