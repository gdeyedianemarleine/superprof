from django.db import models


class LearnerDetails(models.Model):
    child = models.OneToOneField(
        "core.Child", primary_key=True, on_delete=models.CASCADE
    )
    version = models.PositiveIntegerField(default=0)
    encrypted = models.TextField()
    history = models.JSONField(default=list)


class GradeChange(models.Model):
    """Transition déclarée par le parent, sans inférence à partir de l’âge."""

    id = models.BigAutoField(primary_key=True)
    child = models.ForeignKey("core.Child", on_delete=models.CASCADE)
    created = models.DateTimeField(auto_now_add=True)
    encrypted = models.TextField()

    class Meta:
        indexes = [models.Index(fields=["child", "-id"], name="grade_by_learner")]
