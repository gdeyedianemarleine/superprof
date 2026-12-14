import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0008_message_moderation")]
    operations = [
        migrations.CreateModel(
            name="ApplicationDraft",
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
                    models.OneToOneField(on_delete=models.CASCADE, to="core.account"),
                ),
                ("payload", models.TextField(default="")),
            ],
        ),
    ]
