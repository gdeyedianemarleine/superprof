import hashlib, hmac, json, secrets
from datetime import UTC, timedelta, datetime
from cryptography.fernet import Fernet
from base64 import urlsafe_b64encode
from django.conf import settings
from django.core.cache import cache
from django.utils import timezone
from django.db.models import Q
from django.db import transaction
from channels.layers import get_channel_layer
from asgiref.sync import async_to_sync
from django.contrib.gis.geos import Point
from .models import *


def now():
    return timezone.now()


def mins(n):
    return timedelta(minutes=n)


def sec(n):
    return timedelta(seconds=n)


def date(s):
    d = datetime.fromisoformat(s)
    require(d.tzinfo is not None)
    return d.astimezone(UTC)


def digest(s):
    return hmac.new(settings.SECRET_KEY.encode(), s.encode(), "sha256").hexdigest()


cipher = Fernet(
    urlsafe_b64encode(hashlib.sha256(settings.SECRET_KEY.encode()).digest())
)


def seal(obj):
    return cipher.encrypt(json.dumps(obj).encode()).decode()


def open_box(s):
    return json.loads(cipher.decrypt(s))


class Failure(Exception):
    def __init__(self, message, status):
        self.message, self.status = message, status


def require(ok, message="Vérifiez les champs saisis.", status=422):
    if not ok:
        raise Failure(message, status)


def one(q, **kwargs):
    obj = q.filter(**kwargs).first()
    require(obj, "Élément introuvable.", 404)
    return obj


def limit(key, n, seconds):
    cache.add(key, 0, seconds)
    require(cache.incr(key) <= n, "Trop de tentatives. Réessayez plus tard.", 429)


def clean(s, n=100):
    require(isinstance(s, str) and 0 < len(s.strip()) <= n)
    return s.strip()


def point(d):
    x, y = float(d["lon"]), float(d["lat"])
    require(-9 < x < -2 and 4 < y < 11, "Point hors de Côte d’Ivoire.")
    return Point(x, y, srid=4326)


def notify_inbox(recipient_id):
    # Only a hint. HTTP always rechecks identity before revealing any data.
    async_to_sync(get_channel_layer().group_send)(
        f"inbox.{recipient_id}", {"type": "inbox.changed"}
    )


def dispatch_inbox(event_id):
    # Le message réel reste dans Event. Un doublon de signal ne révèle aucun
    # contenu et déclenche uniquement une nouvelle lecture authentifiée.
    stamp = now()
    with transaction.atomic():
        delivery = (
            InboxDelivery.objects.select_for_update(skip_locked=True, of=("self",))
            .select_related("event")
            .filter(event_id=event_id, due__lte=stamp)
            .first()
        )
        if not delivery:
            return
        recipient = delivery.event.recipient_id
        if not recipient or delivery.attempts >= 5:
            delivery.due = None
            delivery.save(update_fields=["due"])
            return
        attempt = delivery.attempts + 1
        delivery.attempts = attempt
        # Un worker interrompu laisse une tâche récupérable.
        delivery.due = stamp + mins(2)
        delivery.save(update_fields=["attempts", "due"])
    current = InboxDelivery.objects.filter(event_id=event_id, attempts=attempt)
    try:
        notify_inbox(recipient)
    except Exception:
        retry = now() + sec(30 * 2 ** (attempt - 1)) if attempt < 5 else None
        current.update(due=retry)
        return
    with transaction.atomic():
        Event.objects.filter(pk=event_id, delivered=None).update(delivered=now())
        current.delete()


@transaction.atomic
def audit(actor, action, obj, recipient=None):
    event = Event.objects.create(
        actor=actor, recipient=recipient, action=action, resource=obj.pk
    )

    if event.recipient_id:
        InboxDelivery.objects.create(event=event, due=now())
        transaction.on_commit(lambda: dispatch_inbox(event.pk), robust=True)


def banned(a, b):
    return Block.objects.filter(Q(owner=a, target=b) | Q(owner=b, target=a)).exists()
