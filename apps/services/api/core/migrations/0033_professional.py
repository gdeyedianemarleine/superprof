from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0032_guardians")]
    operations = [
        migrations.CreateModel(
            name="ProfessionalProfile",
            fields=[
                (
                    "tutor",
                    models.OneToOneField(
                        on_delete=models.CASCADE,
                        primary_key=True,
                        serialize=False,
                        to="core.account",
                    ),
                ),
                ("version", models.PositiveIntegerField(default=0)),
                ("encrypted", models.TextField()),
                ("published", models.BooleanField(default=False)),
            ],
        )
    ]
