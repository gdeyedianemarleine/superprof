import uuid

from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0013_home_lessons")]

    operations = [
        migrations.CreateModel(
            name="Favorite",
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
                    models.ForeignKey(
                        on_delete=models.CASCADE,
                        related_name="favorites",
                        to="core.account",
                    ),
                ),
                (
                    "tutor",
                    models.ForeignKey(
                        on_delete=models.CASCADE, related_name="+", to="core.account"
                    ),
                ),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=["owner", "tutor"], name="unique_favorite_tutor"
                    ),
                    models.CheckConstraint(
                        condition=~models.Q(owner=models.F("tutor")),
                        name="no_self_favorite",
                    ),
                ]
            },
        )
    ]
