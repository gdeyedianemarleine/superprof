from django.db import models

from .models import Account, Entity


class TutorInvite(Entity):
    issuer = models.ForeignKey(Account, on_delete=models.CASCADE, related_name="+")
    recipient = models.ForeignKey(Account, on_delete=models.CASCADE, related_name="+")
    recipient_version = models.PositiveIntegerField()
    kind = models.CharField(max_length=12)
    language = models.CharField(max_length=60)
    expires = models.DateTimeField()
    state = models.CharField(max_length=12, default="pending")

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["recipient"],
                condition=models.Q(state="pending"),
                name="one_pending_tutor_invite",
            )
        ]
        indexes = [
            models.Index(
                fields=["recipient", "-created"], name="tutor_recipient_invites"
            )
        ]
