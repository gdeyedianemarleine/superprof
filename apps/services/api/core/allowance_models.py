from django.db import models


class AllowanceUse(models.Model):
    booking = models.OneToOneField(
        "core.Booking", primary_key=True, on_delete=models.PROTECT
    )
    enrollment = models.ForeignKey(
        "core.Enrollment", on_delete=models.PROTECT, related_name="hour_uses"
    )
    minutes = models.PositiveSmallIntegerField()
    created = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=models.Q(minutes__in=[60, 90, 120]),
                name="allowed_lesson_minutes",
            )
        ]
