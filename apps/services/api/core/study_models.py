"""Accord mensuel strictement limité au binôme et à une matière."""

from django.db import models

from .models import Entity


class StudyGoal(Entity):
    child = models.ForeignKey("Child", on_delete=models.CASCADE)
    tutor = models.ForeignKey("Account", on_delete=models.CASCADE)
    subject = models.ForeignKey("Subject", on_delete=models.PROTECT)
    month = models.DateField()
    shared = models.BooleanField(default=False)
    export_allowed = models.BooleanField(default=False)
    payload = models.TextField(default="")
    extra = models.CharField(max_length=16, default="none")

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["child", "tutor", "subject", "month"], name="study_goal_scope"
            )
        ]
