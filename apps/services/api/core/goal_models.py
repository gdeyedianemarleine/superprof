"""Objectif et dépenses mensuels privés du répétiteur."""

from django.db import models
from .models import Account, Entity


class TeacherGoal(Entity):
    owner = models.ForeignKey(Account, on_delete=models.CASCADE)
    month = models.DateField()
    goal = models.PositiveIntegerField(default=0)
    costs = models.PositiveIntegerField(default=0)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["owner", "month"], name="one_teacher_goal_per_month"
            ),
            models.CheckConstraint(
                condition=models.Q(month__day=1), name="goal_first_of_month"
            ),
        ]
