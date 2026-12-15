from uuid import uuid4
from django.db import migrations, models as m


def base():
    return [
        ("id", m.UUIDField(default=uuid4, primary_key=True, serialize=False)),
        ("created", m.DateTimeField(auto_now_add=True)),
        ("version", m.IntegerField(default=1)),
        ("amount", m.PositiveIntegerField()),
    ]


class Migration(migrations.Migration):
    dependencies = [("core", "0019_waitlist")]
    operations = [
        migrations.CreateModel(
            name="Refund",
            fields=base()
            + [
                (
                    "checkout",
                    m.ForeignKey(
                        to="core.checkout", related_name="refunds", on_delete=m.PROTECT
                    ),
                ),
                ("state", m.CharField(max_length=12, default="pending", db_index=True)),
                ("reason", m.TextField()),
                ("decision", m.TextField(default="")),
            ],
            options={
                "constraints": [
                    m.CheckConstraint(
                        condition=m.Q(amount__gt=0), name="positive_refund"
                    ),
                    m.CheckConstraint(
                        condition=m.Q(state__in=["pending", "declined", "confirmed"]),
                        name="refund_state",
                    ),
                ]
            },
        ),
        migrations.CreateModel(
            name="Settlement",
            fields=base()
            + [
                (
                    "checkout",
                    m.ForeignKey(
                        to="core.checkout",
                        related_name="settlements",
                        on_delete=m.PROTECT,
                    ),
                ),
                (
                    "refund",
                    m.OneToOneField(to="core.refund", null=True, on_delete=m.PROTECT),
                ),
                ("commission", m.PositiveIntegerField(default=0)),
                ("external_hash", m.CharField(max_length=64, unique=True)),
                ("evidence_hash", m.CharField(max_length=64, unique=True)),
            ],
            options={
                "constraints": [
                    m.CheckConstraint(
                        condition=m.Q(amount__gt=0), name="positive_settlement"
                    ),
                    m.CheckConstraint(
                        condition=m.Q(refund__isnull=True) | m.Q(commission=0),
                        name="no_refund_fee",
                    ),
                ]
            },
        ),
    ]
