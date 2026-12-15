import uuid
from django.db import migrations, models


def fields():
    return [
        ("id", models.UUIDField(default=uuid.uuid4, primary_key=True, serialize=False)),
        ("created", models.DateTimeField(auto_now_add=True)),
        ("version", models.IntegerField(default=1)),
    ]


class Migration(migrations.Migration):
    dependencies = [("core", "0030_campaigns")]
    operations = [
        migrations.CreateModel(
            name="Plan",
            fields=fields() + [("published", models.BooleanField(default=False))],
        ),
        migrations.CreateModel(
            name="PlanRevision",
            fields=fields()
            + [
                ("plan", models.ForeignKey(on_delete=models.PROTECT, to="core.plan")),
                ("terms", models.JSONField()),
                ("coupon", models.TextField(default="")),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=("plan", "version"), name="plan_terms_version"
                    )
                ]
            },
        ),
        migrations.CreateModel(
            name="Enrollment",
            fields=fields()
            + [
                (
                    "owner",
                    models.ForeignKey(on_delete=models.CASCADE, to="core.account"),
                ),
                (
                    "revision",
                    models.ForeignKey(on_delete=models.PROTECT, to="core.planrevision"),
                ),
                ("mode", models.CharField(max_length=12)),
                ("quote", models.PositiveIntegerField()),
                ("expires", models.DateTimeField()),
                ("cancelled", models.DateTimeField(null=True)),
            ],
            options={
                "indexes": [
                    models.Index(
                        fields=["owner", "-created"], name="enrollment_owner_recent"
                    )
                ]
            },
        ),
    ]
