import hashlib, hmac, json, secrets
from datetime import UTC, timedelta, datetime
from cryptography.fernet import Fernet
from base64 import urlsafe_b64encode
from django.conf import settings
from django.core.cache import cache
from django.utils import timezone
from django.db.models import Q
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


def audit(actor, action, obj, recipient=None):
    Event.objects.create(
        actor=actor, recipient=recipient, action=action, resource=obj.pk
    )


def banned(a, b):
    return Block.objects.filter(Q(owner=a, target=b) | Q(owner=b, target=a)).exists()
