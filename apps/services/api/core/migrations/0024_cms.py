import uuid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0023_school")]
    operations = [
        migrations.CreateModel(
            name="CmsEntry",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("fixture", models.BooleanField()),
                ("kind", models.CharField(max_length=20)),
                ("slug", models.SlugField(max_length=90)),
                ("version", models.PositiveIntegerField(default=1)),
                ("latest", models.PositiveIntegerField(default=1)),
                ("published", models.PositiveIntegerField(null=True)),
                ("published_at", models.DateTimeField(null=True)),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=["fixture", "slug"], name="cms_unique_slug"
                    )
                ]
            },
        ),
        migrations.CreateModel(
            name="CmsRevision",
            fields=[
                (
                    "id",
                    models.UUIDField(
                        default=uuid.uuid4, primary_key=True, serialize=False
                    ),
                ),
                ("number", models.PositiveIntegerField()),
                ("title", models.CharField(max_length=140)),
                ("body", models.TextField()),
                ("description", models.CharField(max_length=180)),
                ("created", models.DateTimeField(auto_now_add=True)),
                (
                    "entry",
                    models.ForeignKey(on_delete=models.PROTECT, to="core.cmsentry"),
                ),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(
                        fields=["entry", "number"], name="cms_unique_version"
                    )
                ]
            },
        ),
    ]
