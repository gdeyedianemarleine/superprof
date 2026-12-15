from django.db import models as m
from .models import Account, Child, Entity


class GuardianGrant(Entity):
    child = m.ForeignKey(Child, on_delete=m.CASCADE)
    owner = m.ForeignKey(
        Account, on_delete=m.CASCADE, related_name="guardian_invitations"
    )
    recipient = m.ForeignKey(
        Account, on_delete=m.CASCADE, null=True, related_name="guardian_access"
    )
    phone_hash = m.CharField(max_length=64)
    secret = m.CharField(max_length=64, unique=True, null=True)
    expires = m.DateTimeField()
    revoked = m.BooleanField(default=False)
