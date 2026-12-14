import os
from pathlib import Path
from .territories import select

ENV = os.getenv("MINPROF_ENV", "local")
if ENV not in ("local", "test"):
    raise RuntimeError(
        "Production verrouillée : prestataires et contrôles du pilote non validés"
    )
SECRET_KEY = os.getenv("DJANGO_SECRET", "minprof-local-development-only")
EXTERNAL = (
    os.getenv("JEKO_ENABLED") == "1"
    or os.getenv("MINPROF_SMTP_EXTERNAL") == "true"
    or os.getenv("SMS_MODE") == "gateway"
)
if EXTERNAL and (len(SECRET_KEY) < 40 or len(set(SECRET_KEY)) < 12):
    raise RuntimeError(
        "Configurez un secret Django aléatoire et privé avant toute connexion externe."
    )
ALLOWED_HOSTS = ["localhost", "127.0.0.1", "testserver", ".preview.chatgpt.site", "api"]
ROOT_URLCONF = "core.urls"
INSTALLED_APPS = [
    "django.contrib.contenttypes",
    "django.contrib.gis",
    "rest_framework",
    "core",
]
REST_FRAMEWORK = {
    "UNAUTHENTICATED_USER": None,
    "DEFAULT_AUTHENTICATION_CLASSES": [],
    "DEFAULT_RENDERER_CLASSES": ["rest_framework.renderers.JSONRenderer"],
}
DATABASES = {
    "default": dict(
        ENGINE="django.contrib.gis.db.backends.postgis",
        HOST=os.getenv("DB_HOST", "127.0.0.1"),
        NAME=os.getenv("DB_NAME", "minprof"),
        USER="postgres",
        PASSWORD=os.getenv("DB_PASSWORD", "local"),
    )
}
CITY_CODE = os.getenv("MINPROF_CITY", "abidjan")
CITY = select(CITY_CODE, DATABASES["default"]["NAME"])
REDIS = os.getenv("REDIS_URL", "redis://127.0.0.1:6379")
CHANNEL_LAYERS = {
    "default": {
        "BACKEND": "channels_redis.core.RedisChannelLayer",
        # Allow the five-second blocking read in channels_redis to finish.
        "CONFIG": {"hosts": [{"address": REDIS, "socket_timeout": 15}]},
    }
}
CACHES = {
    "default": {
        "BACKEND": "django.core.cache.backends.redis.RedisCache",
        "LOCATION": REDIS + ("/2" if ENV == "test" else "/1"),
    }
}
if CITY_CODE != "abidjan":
    CACHES["default"]["KEY_PREFIX"] = "minprof:" + CITY_CODE
    CHANNEL_LAYERS["default"]["CONFIG"]["prefix"] = "minprof-" + CITY_CODE
TIME_ZONE = "Africa/Abidjan"
USE_TZ = True
WEB = Path(__file__).resolve().parents[3] / "apps/flutter/build/web"
MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
]
WHITENOISE_ROOT = WEB if WEB.exists() else None
WHITENOISE_INDEX_FILE = True
DATA_UPLOAD_MAX_MEMORY_SIZE = 4000000
STATIC_URL = "/static/"
