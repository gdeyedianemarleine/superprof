import uuid
from django.db import migrations, models as m


class Migration(migrations.Migration):
    dependencies = [("core", "0031_plans")]
    operations = [
        migrations.CreateModel(
            name="GuardianGrant",
            fields=[
                (
                    "id",
                    m.UUIDField(primary_key=True, default=uuid.uuid4, serialize=False),
                ),
                ("created", m.DateTimeField(auto_now_add=True)),
                ("version", m.IntegerField(default=1)),
                ("child", m.ForeignKey("core.child", on_delete=m.CASCADE)),
                (
                    "owner",
                    m.ForeignKey(
                        "core.account",
                        on_delete=m.CASCADE,
                        related_name="guardian_invitations",
                    ),
                ),
                (
                    "recipient",
                    m.ForeignKey(
                        "core.account",
                        on_delete=m.CASCADE,
                        null=True,
                        related_name="guardian_access",
                    ),
                ),
                ("phone_hash", m.CharField(max_length=64)),
                ("secret", m.CharField(max_length=64, unique=True, null=True)),
                ("expires", m.DateTimeField()),
                ("revoked", m.BooleanField(default=False)),
            ],
        )
    ]
