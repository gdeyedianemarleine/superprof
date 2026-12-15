import uuid
from django.db import migrations, models as m


class Migration(migrations.Migration):
    dependencies = [("core", "0029_library")]
    operations = [
        migrations.CreateModel(
            name="Campaign",
            fields=[
                (
                    "id",
                    m.UUIDField(default=uuid.uuid4, primary_key=True, serialize=False),
                ),
                ("created", m.DateTimeField(auto_now_add=True)),
                ("fixture", m.BooleanField()),
                ("title", m.CharField(max_length=100)),
                ("body", m.TextField()),
                ("audience", m.CharField(max_length=10)),
                ("city", m.BigIntegerField(null=True)),
                ("category", m.CharField(max_length=16)),
                ("start", m.DateTimeField(db_index=True, null=True)),
                ("end", m.DateTimeField(null=True)),
                ("cancelled", m.BooleanField(default=False)),
            ],
        ),
        migrations.CreateModel(
            name="CampaignPreference",
            fields=[
                (
                    "owner",
                    m.OneToOneField(
                        on_delete=m.CASCADE,
                        primary_key=True,
                        serialize=False,
                        to="core.account",
                    ),
                ),
                ("city", m.BigIntegerField(null=True)),
                ("newsletter", m.BooleanField(default=False)),
                ("announcement", m.BooleanField(default=False)),
            ],
        ),
        migrations.CreateModel(
            name="CampaignRead",
            fields=[
                ("id", m.BigAutoField(primary_key=True, serialize=False)),
                ("owner", m.ForeignKey(on_delete=m.CASCADE, to="core.account")),
                ("campaign", m.ForeignKey(on_delete=m.CASCADE, to="core.campaign")),
                ("created", m.DateTimeField(auto_now_add=True)),
            ],
            options={
                "constraints": [
                    m.UniqueConstraint(
                        fields=("owner", "campaign"), name="campaign_open_once"
                    )
                ]
            },
        ),
    ]
