"""Forfaits de suivi sans solde monétaire."""

from uuid import uuid4
from django.db import models


class LessonPackage(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    child = models.ForeignKey("core.Child", on_delete=models.CASCADE)
    subject = models.CharField(max_length=100)
    start = models.DateField()
    end = models.DateField()
    quota = models.PositiveSmallIntegerField()
    closed = models.DateTimeField(null=True)

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=models.Q(
                    end__gte=models.F("start"), quota__gte=1, quota__lte=100
                ),
                name="package_valid_bounds",
            ),
        ]


class PackageUse(models.Model):
    booking = models.OneToOneField(
        "core.Booking", primary_key=True, on_delete=models.PROTECT
    )
    package = models.ForeignKey(
        LessonPackage, related_name="uses", on_delete=models.PROTECT
    )
    consumed = models.DateTimeField(auto_now_add=True)
    restored = models.DateTimeField(null=True)
