import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0033_professional")]
    operations = [
        migrations.CreateModel(
            name="HomeworkRevision",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("version", models.IntegerField(default=1)),
                ("state", models.CharField(max_length=12)),
                ("due", models.DateField()),
                ("payload", models.TextField()),
                (
                    "booking",
                    models.ForeignKey(on_delete=models.CASCADE, to="core.booking"),
                ),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=["booking", "version"], name="homework_version"
                    )
                ]
            },
        ),
    ]
