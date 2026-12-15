from django.db import models
from .models import Account, Entity


class Plan(Entity):
    published = models.BooleanField(default=False)


class PlanRevision(Entity):
    plan = models.ForeignKey(Plan, on_delete=models.PROTECT)
    terms = models.JSONField()
    coupon = models.TextField(default="")

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["plan", "version"], name="plan_terms_version"
            )
        ]


class Enrollment(Entity):
    owner = models.ForeignKey(Account, on_delete=models.CASCADE)
    revision = models.ForeignKey(PlanRevision, on_delete=models.PROTECT)
    mode = models.CharField(max_length=12)
    quote = models.PositiveIntegerField()
    expires = models.DateTimeField()
    cancelled = models.DateTimeField(null=True)

    class Meta:
        indexes = [
            models.Index(fields=["owner", "-created"], name="enrollment_owner_recent")
        ]


class PlanPayment(Entity):
    enrollment = models.OneToOneField(
        Enrollment, related_name="payment", on_delete=models.PROTECT
    )
    amount = models.PositiveIntegerField()
    method = models.CharField(max_length=12)
    state = models.CharField(max_length=12, default="review")
    request_id = models.UUIDField(unique=True, null=True)
    paid_at = models.DateTimeField(null=True)
    next_check = models.DateTimeField()
