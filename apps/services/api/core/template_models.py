from django.db import models
from .models import Entity


class ReportTemplate(Entity):
    published = models.BooleanField(default=False)
    title = models.CharField(max_length=70, unique=True)


class TemplateRevision(Entity):
    template = models.ForeignKey(ReportTemplate, on_delete=models.PROTECT)
    title = models.CharField(max_length=70)
    prompts = models.JSONField()
    published = models.BooleanField()

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["template", "version"], name="unique_report_revision"
            )
        ]
