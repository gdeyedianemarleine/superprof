import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0022_service_zones")]
    operations = [
        migrations.CreateModel(
            name="SchoolRecord",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("created", models.DateTimeField(auto_now_add=True)),
                ("version", models.IntegerField(default=1)),
                ("day", models.DateField()),
                ("token", models.CharField(max_length=40)),
                ("payload", models.TextField()),
                (
                    "author",
                    models.ForeignKey(on_delete=models.CASCADE, to="core.account"),
                ),
                (
                    "booking",
                    models.ForeignKey(
                        null=True, on_delete=models.CASCADE, to="core.booking"
                    ),
                ),
                ("child", models.ForeignKey(on_delete=models.CASCADE, to="core.child")),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=("author", "token"), name="school_record_once"
                    )
                ],
                "indexes": [
                    models.Index(fields=["child", "day"], name="school_child_day")
                ],
            },
        ),
    ]
