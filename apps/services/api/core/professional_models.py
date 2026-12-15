from django.db import models


class ProfessionalProfile(models.Model):
    tutor = models.OneToOneField(
        "core.Account", primary_key=True, on_delete=models.CASCADE
    )
    version = models.PositiveIntegerField(default=0)
    encrypted = models.TextField()
    published = models.BooleanField(default=False)
