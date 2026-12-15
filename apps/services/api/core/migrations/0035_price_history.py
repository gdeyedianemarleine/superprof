import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0034_homework")]
    operations = [
        migrations.CreateModel(
            name="PriceRevision",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("version", models.IntegerField(default=1)),
                ("offer", models.ForeignKey(on_delete=models.CASCADE, to="core.offer")),
                ("subject", models.TextField()),
                ("grade", models.TextField()),
                ("area", models.TextField()),
                ("kind", models.CharField(max_length=12)),
                ("before", models.JSONField(null=True)),
                ("after", models.JSONField()),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=["offer", "version"], name="price_revision_per_offer"
                    )
                ]
            },
        )
    ]
