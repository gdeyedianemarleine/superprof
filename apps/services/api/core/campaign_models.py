"""Campagnes dans l’application, sans envoi externe."""

from uuid import uuid4
from django.db import models as m


class Campaign(m.Model):
    id = m.UUIDField(primary_key=True, default=uuid4)
    created = m.DateTimeField(auto_now_add=True)
    fixture = m.BooleanField()
    title = m.CharField(max_length=100)
    body = m.TextField()
    audience = m.CharField(max_length=10)
    city = m.BigIntegerField(null=True)
    category = m.CharField(max_length=16)
    start = m.DateTimeField(null=True, db_index=True)
    end = m.DateTimeField(null=True)
    cancelled = m.BooleanField(default=False)


class CampaignPreference(m.Model):
    owner = m.OneToOneField("core.Account", on_delete=m.CASCADE, primary_key=True)
    city = m.BigIntegerField(null=True)
    newsletter = m.BooleanField(default=False)
    announcement = m.BooleanField(default=False)


class CampaignRead(m.Model):
    id = m.BigAutoField(primary_key=True)
    owner = m.ForeignKey("core.Account", on_delete=m.CASCADE)
    campaign = m.ForeignKey(Campaign, on_delete=m.CASCADE)
    created = m.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            m.UniqueConstraint(fields=["owner", "campaign"], name="campaign_open_once")
        ]
