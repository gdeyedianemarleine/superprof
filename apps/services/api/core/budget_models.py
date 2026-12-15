from django.db import models
from .models import Entity, Account


class FamilyBudget(Entity):
    owner = models.ForeignKey(Account, on_delete=models.CASCADE)
    month = models.DateField()
    amount = models.PositiveIntegerField()
    alert = models.BooleanField(default=False)
    notified = models.BooleanField(default=False)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["owner", "month"], name="budget_by_month")
        ]
