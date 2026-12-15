from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0015_coverage")]
    operations = [
        migrations.AddField(
            model_name="booking",
            name="reschedule",
            field=models.JSONField(default=dict),
        )
    ]
