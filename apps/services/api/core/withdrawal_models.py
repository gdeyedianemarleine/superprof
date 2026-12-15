"""Demandes de retrait sur une séance payée, sans coordonnées bancaires."""

from django.db import models as m
from .models import Entity, Checkout
from .settlement_models import Settlement


class Withdrawal(Entity):
    checkout = m.ForeignKey(Checkout, on_delete=m.PROTECT, related_name="withdrawals")
    amount = m.PositiveIntegerField()
    commission = m.PositiveIntegerField()
    state = m.CharField(default="pending", max_length=10, db_index=True)
    decision = m.TextField(default="")
    decided_at = m.DateTimeField(null=True)
    settlement = m.OneToOneField(Settlement, null=True, on_delete=m.PROTECT)

    class Meta:
        constraints = [
            m.UniqueConstraint(
                fields=["checkout"],
                condition=m.Q(state__in=["pending", "approved", "confirmed"]),
                name="one_live_teacher_withdrawal",
            ),
            m.CheckConstraint(condition=m.Q(amount__gt=0), name="withdrawal_positive"),
            m.CheckConstraint(
                condition=(
                    m.Q(
                        state="confirmed",
                        settlement__isnull=False,
                        decided_at__isnull=False,
                    )
                    | m.Q(
                        state="pending",
                        settlement__isnull=True,
                        decided_at__isnull=True,
                    )
                    | m.Q(
                        state__in=["approved", "cancelled", "declined"],
                        settlement__isnull=True,
                        decided_at__isnull=False,
                    )
                ),
                name="withdrawal_proof_consistency",
            ),
        ]
