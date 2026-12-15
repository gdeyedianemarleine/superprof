import django.db.models.deletion
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0027_contact")]
    operations = [
        migrations.CreateModel(
            name="LearnerDetails",
            fields=[
                (
                    "child",
                    models.OneToOneField(
                        on_delete=django.db.models.deletion.CASCADE,
                        primary_key=True,
                        serialize=False,
                        to="core.child",
                    ),
                ),
                ("version", models.PositiveIntegerField(default=0)),
                ("encrypted", models.TextField()),
                ("history", models.JSONField(default=list)),
            ],
        ),
    ]
