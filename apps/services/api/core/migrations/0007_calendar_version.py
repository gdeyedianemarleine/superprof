from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0006_moderation_quarantine")]
    operations = [
        migrations.AddField(
            model_name="account",
            name="calendar_version",
            field=models.PositiveIntegerField(default=1),
        ),
    ]
