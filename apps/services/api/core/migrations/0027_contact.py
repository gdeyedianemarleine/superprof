import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0026_budget")]
    operations = [
        migrations.CreateModel(
            name="ContactRequest",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("updated", models.DateTimeField(auto_now=True)),
                (
                    "state",
                    models.CharField(db_index=True, default="new", max_length=12),
                ),
                ("payload", models.TextField()),
                ("version", models.PositiveIntegerField(default=1)),
            ],
        )
    ]
