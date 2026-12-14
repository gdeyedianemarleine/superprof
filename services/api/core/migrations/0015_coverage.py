from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0014_favorites")]
    operations = [
        migrations.CreateModel(
            name="SearchCoverage",
            fields=[
                ("id", models.BigAutoField(primary_key=True, serialize=False)),
                ("day", models.DateField()),
                ("fixture", models.BooleanField()),
                ("area", models.CharField(max_length=100)),
                ("subject", models.CharField(max_length=100)),
                ("searches", models.PositiveBigIntegerField(default=0)),
                ("empty", models.PositiveBigIntegerField(default=0)),
                ("eligible", models.BooleanField(default=False)),
                ("fingerprints", models.JSONField(default=list)),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=["fixture", "day", "area", "subject"],
                        name="unique_daily_search_coverage",
                    )
                ]
            },
        )
    ]
