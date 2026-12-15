import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0025_recruitment")]
    operations = [
        migrations.CreateModel(
            name="FamilyBudget",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("version", models.IntegerField(default=1)),
                ("month", models.DateField()),
                ("amount", models.PositiveIntegerField()),
                ("alert", models.BooleanField(default=False)),
                ("notified", models.BooleanField(default=False)),
                (
                    "owner",
                    models.ForeignKey(on_delete=models.CASCADE, to="core.account"),
                ),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=("owner", "month"), name="budget_by_month"
                    )
                ]
            },
        )
    ]
