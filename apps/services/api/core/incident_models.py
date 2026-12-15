from django.db import models

from .models import Account, Booking, Entity


class SafetyIncident(Entity):
    booking = models.ForeignKey(Booking, on_delete=models.PROTECT, related_name="+")
    author = models.ForeignKey(Account, on_delete=models.PROTECT, related_name="+")
    assigned = models.ForeignKey(
        Account, on_delete=models.PROTECT, null=True, related_name="+"
    )
    category = models.CharField(max_length=12)
    encrypted = models.TextField()
    state = models.CharField(max_length=12, default="open")
    warned = models.BooleanField(default=False)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["booking", "author", "category"],
                condition=~models.Q(state="closed"),
                name="one_pending_incident_per_category",
            ),
        ]
        indexes = [
            models.Index(fields=["state", "category", "created"], name="incident_queue")
        ]
