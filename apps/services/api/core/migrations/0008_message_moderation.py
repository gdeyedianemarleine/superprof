import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0007_calendar_version")]

    operations = [
        migrations.CreateModel(
            name="MessageModeration",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("version", models.IntegerField(default=1)),
                ("state", models.CharField(default="Signalé", max_length=32)),
                ("reason", models.TextField(default="")),
                ("decision", models.TextField(default="")),
                ("appeal", models.TextField(default="")),
                ("final_decision", models.TextField(default="")),
                (
                    "agent",
                    models.ForeignKey(
                        null=True,
                        on_delete=models.PROTECT,
                        related_name="message_cases",
                        to="core.account",
                    ),
                ),
                (
                    "message",
                    models.OneToOneField(
                        on_delete=models.CASCADE,
                        related_name="moderation",
                        to="core.message",
                    ),
                ),
            ],
            options={"abstract": False},
        )
    ]
