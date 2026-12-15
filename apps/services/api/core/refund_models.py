"""Demandes de remboursement de paiements d'abonnement."""

from django.db import models
from .models import Entity
from .plan_models import PlanPayment


class PlanRefund(Entity):
    payment = models.ForeignKey(
        PlanPayment, related_name="refunds", on_delete=models.PROTECT
    )
    amount = models.PositiveIntegerField()
    reason = models.TextField()
    decision = models.TextField(default="")
    state = models.CharField(max_length=12, default="pending")
    decided_at = models.DateTimeField(null=True)
    confirmed_at = models.DateTimeField(null=True)
    external_hash = models.CharField(max_length=64, null=True, unique=True)
    evidence_hash = models.CharField(max_length=64, null=True, unique=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["payment"],
                condition=models.Q(state__in=["pending", "approved"]),
                name="one_active_plan_refund",
            ),
            models.CheckConstraint(
                condition=models.Q(amount__gt=0), name="positive_plan_refund"
            ),
        ]
