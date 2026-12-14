import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0020_settlements")]
    operations = [
        migrations.CreateModel(
            name="LessonPackage",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("subject", models.CharField(max_length=100)),
                ("start", models.DateField()),
                ("end", models.DateField()),
                ("quota", models.PositiveSmallIntegerField()),
                ("closed", models.DateTimeField(null=True)),
                ("child", models.ForeignKey(on_delete=models.CASCADE, to="core.child")),
            ],
            options={
                "constraints": [
                    models.CheckConstraint(
                        condition=models.Q(
                            end__gte=models.F("start"), quota__gte=1, quota__lte=100
                        ),
                        name="package_valid_bounds",
                    )
                ]
            },
        ),
        migrations.CreateModel(
            name="PackageUse",
            fields=[
                (
                    "booking",
                    models.OneToOneField(
                        on_delete=models.PROTECT,
                        primary_key=True,
                        serialize=False,
                        to="core.booking",
                    ),
                ),
                ("consumed", models.DateTimeField(auto_now_add=True)),
                ("restored", models.DateTimeField(null=True)),
                (
                    "package",
                    models.ForeignKey(
                        on_delete=models.PROTECT,
                        related_name="uses",
                        to="core.lessonpackage",
                    ),
                ),
            ],
        ),
    ]
