"""Consentement lié à la révision de formule de l'adhésion courante."""
from django.db import models
from .models import Account, Entity
from .plan_models import Enrollment


class RenewalPolicy(Entity):
    owner = models.OneToOneField(Account, on_delete=models.CASCADE)
    enrollment = models.ForeignKey(Enrollment, on_delete=models.CASCADE)
    enabled = models.BooleanField(default=False, db_index=True)
