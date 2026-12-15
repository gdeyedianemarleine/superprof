"""Demandes de remboursement et preuves comptables, sans données bancaires."""

from django.db import models as m
from .models import Entity, Checkout


class Refund(Entity):
    checkout = m.ForeignKey(Checkout, related_name="refunds", on_delete=m.PROTECT)
    amount = m.PositiveIntegerField()
    state = m.CharField(max_length=12, default="pending", db_index=True)
    reason = m.TextField()
    decision = m.TextField(default="")

    class Meta:
        constraints = [
            m.CheckConstraint(condition=m.Q(amount__gt=0), name="positive_refund"),
            m.CheckConstraint(
                condition=m.Q(state__in=["pending", "declined", "confirmed"]),
                name="refund_state",
            ),
        ]


class Settlement(Entity):
    """Une ligne n'existe qu'après vérification externe. Montants en XOF."""

    checkout = m.ForeignKey(Checkout, related_name="settlements", on_delete=m.PROTECT)
    refund = m.OneToOneField(Refund, null=True, on_delete=m.PROTECT)
    amount = m.PositiveIntegerField()
    commission = m.PositiveIntegerField(default=0)
    external_hash = m.CharField(max_length=64, unique=True)
    evidence_hash = m.CharField(max_length=64, unique=True)

    class Meta:
        constraints = [
            m.CheckConstraint(condition=m.Q(amount__gt=0), name="positive_settlement"),
            m.CheckConstraint(
                condition=m.Q(refund__isnull=True) | m.Q(commission=0),
                name="no_refund_fee",
            ),
        ]

    def save(self, *args, **kwargs):
        if not self._state.adding:
            raise ValueError("Écriture définitive.")
        kwargs["force_insert"] = True
        return super().save(*args, **kwargs)

    def delete(self, *args, **kwargs):
        raise ValueError("Écriture définitive.")
