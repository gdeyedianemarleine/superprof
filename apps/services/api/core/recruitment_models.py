from uuid import uuid4
from django.db import models as m


class Record(m.Model):
    id = m.UUIDField(primary_key=True, default=uuid4, serialize=False)
    created = m.DateTimeField(auto_now_add=True)

    class Meta:
        abstract = True


class CareerPost(Record):
    fixture = m.BooleanField()
    kind = m.CharField(max_length=12)
    title = m.CharField(max_length=120)
    school = m.CharField(max_length=100)
    area = m.CharField(max_length=100)
    subject = m.CharField(max_length=100)
    qualification = m.CharField(max_length=100)
    description = m.TextField()
    chapters = m.JSONField(default=list)
    deadline = m.DateField()
    state = m.CharField(max_length=12, default="draft")


class CareerApplication(Record):
    post = m.ForeignKey(CareerPost, on_delete=m.CASCADE)
    tutor = m.ForeignKey("core.Account", on_delete=m.CASCADE)
    diploma = m.CharField(max_length=100, default="")
    years = m.PositiveSmallIntegerField(default=0)
    cv = m.TextField(default="")
    state = m.CharField(max_length=16, default="pending")
    interview = m.DateTimeField(null=True)
    progress = m.PositiveSmallIntegerField(default=0)
    version = m.PositiveIntegerField(default=1)
    certified = m.DateTimeField(null=True)

    class Meta:
        constraints = [
            m.UniqueConstraint(fields=["post", "tutor"], name="one_career_application")
        ]


class CareerFavorite(Record):
    post = m.ForeignKey(CareerPost, on_delete=m.CASCADE)
    tutor = m.ForeignKey("core.Account", on_delete=m.CASCADE)

    class Meta:
        constraints = [
            m.UniqueConstraint(fields=["post", "tutor"], name="one_career_favorite")
        ]


class CareerSubscription(Record):
    tutor = m.OneToOneField("core.Account", on_delete=m.CASCADE)
