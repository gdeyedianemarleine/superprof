import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0028_learner_details")]
    operations = [
        migrations.CreateModel(
            name="TeachingResource",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("version", models.IntegerField(default=1)),
                (
                    "owner",
                    models.ForeignKey(on_delete=models.CASCADE, to="core.account"),
                ),
                ("kind", models.CharField(max_length=24)),
                ("updated", models.DateTimeField(auto_now=True)),
                ("metadata", models.TextField()),
                ("statement", models.TextField()),
                ("solution", models.TextField()),
            ],
            options={
                "indexes": [
                    models.Index(
                        fields=["owner", "-updated", "-id"], name="library_owner_latest"
                    )
                ]
            },
        )
    ]
