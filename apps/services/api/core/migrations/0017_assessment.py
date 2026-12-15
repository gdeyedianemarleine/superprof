from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0016_reschedule")]

    operations = [
        migrations.AddField(
            model_name="booking",
            name="assessment",
            field=models.JSONField(default=dict),
        ),
    ]
