"""La réponse à un avis reste privée jusqu’à la décision de l’assistance."""

from django.db import models

from .models import Account, Booking, Entity


class ReviewReply(Entity):
    booking = models.OneToOneField(
        Booking, related_name="review_reply", on_delete=models.PROTECT
    )
    agent = models.ForeignKey(
        Account, null=True, related_name="reply_cases", on_delete=models.PROTECT
    )
    text = models.CharField(max_length=400)
    state = models.CharField(max_length=12, default="pending", db_index=True)
    reason = models.CharField(max_length=32, default="")
