from django.db import models
from .models import Booking, Entity


class LessonExtension(Entity):
    booking = models.OneToOneField(Booking, on_delete=models.CASCADE)
    minutes = models.PositiveSmallIntegerField()
    state = models.CharField(max_length=10, default="pending")

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=models.Q(
                    minutes__in=(5, 10, 15, 30),
                    state__in=("pending", "declined", "withdrawn", "accepted"),
                ),
                name="lesson_extension_valid",
            )
        ]
