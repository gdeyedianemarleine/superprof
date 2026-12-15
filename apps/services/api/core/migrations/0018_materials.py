import uuid

from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0017_assessment")]
    operations = [
        migrations.CreateModel(
            name="Material",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("title", models.TextField()),
                ("body", models.TextField()),
                ("size", models.PositiveIntegerField()),
                ("fingerprint", models.CharField(max_length=64)),
                (
                    "booking",
                    models.ForeignKey(
                        on_delete=models.CASCADE,
                        related_name="materials",
                        to="core.booking",
                    ),
                ),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=("booking", "fingerprint"), name="unique_lesson_material"
                    )
                ]
            },
        )
    ]
