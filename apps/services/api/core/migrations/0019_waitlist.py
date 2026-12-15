import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0018_materials")]
    operations = [
        migrations.CreateModel(
            name="WaitEntry",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("filters", models.JSONField()),
                ("expires", models.DateTimeField(db_index=True)),
                ("next_check", models.DateTimeField(db_index=True)),
                ("home", models.ForeignKey(on_delete=models.CASCADE, to="core.home")),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=["home", "filters"], name="unique_home_alert"
                    )
                ]
            },
        )
    ]
