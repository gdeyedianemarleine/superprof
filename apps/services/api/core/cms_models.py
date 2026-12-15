"""Edition et publication indépendantes des contenus textuels."""

from uuid import uuid4

from django.db import models


class CmsEntry(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    fixture = models.BooleanField()
    kind = models.CharField(max_length=20)
    slug = models.SlugField(max_length=90)
    version = models.PositiveIntegerField(default=1)
    latest = models.PositiveIntegerField(default=1)
    published = models.PositiveIntegerField(null=True)
    published_at = models.DateTimeField(null=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["fixture", "slug"], name="cms_unique_slug")
        ]


class CmsRevision(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    entry = models.ForeignKey(CmsEntry, on_delete=models.PROTECT)
    number = models.PositiveIntegerField()
    title = models.CharField(max_length=140)
    body = models.TextField()
    description = models.CharField(max_length=180)
    created = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["entry", "number"], name="cms_unique_version"
            )
        ]


class ContactRequest(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    created = models.DateTimeField(auto_now_add=True)
    updated = models.DateTimeField(auto_now=True)
    state = models.CharField(default="new", max_length=12, db_index=True)
    payload = models.TextField()
    version = models.PositiveIntegerField(default=1)
