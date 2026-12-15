import os
import sys
from pathlib import Path
from .territories import select

ENV = os.getenv("MINPROF_ENV", "local")
if ENV not in ("local", "test", "production"):
    raise RuntimeError("MINPROF_ENV inconnu.")
PRODUCTION = ENV == "production"
TESTING = sys.argv[1:2] == ["test"] and Path(sys.argv[0]).name == "manage.py"
if TESTING:
    if PRODUCTION:
        raise RuntimeError("Exécutez la suite dans une base de test isolée.")
    ENV = "test"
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
EXTERNAL = EXTERNAL or not TESTING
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
REDIS = os.getenv("REDIS_URL", "redis://127.0.0.1:6379")
if PRODUCTION:
    from .production import configure, cache_config

    ALLOWED_HOSTS, _database, REDIS = configure(os.environ)
    DATABASES["default"].update(_database)
    SECURE_SSL_REDIRECT = True
    SECURE_HSTS_SECONDS = 31536000
    # L’extension aux sous-domaines nécessite la maîtrise de toute la zone DNS.
    SECURE_HSTS_INCLUDE_SUBDOMAINS = SECURE_HSTS_PRELOAD = (
        os.getenv("MINPROF_HSTS_PRELOAD") == "true"
    )
    SECURE_REFERRER_POLICY = "no-referrer"
    SESSION_COOKIE_SECURE = CSRF_COOKIE_SECURE = True
    SESSION_COOKIE_SAMESITE = CSRF_COOKIE_SAMESITE = "Strict"
    if os.getenv("MINPROF_TRUST_PROXY") == "true":
        SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
CITY_CODE = os.getenv("MINPROF_CITY", "abidjan")
CITY = select(CITY_CODE, DATABASES["default"]["NAME"])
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
if PRODUCTION:
    CACHES["default"] = cache_config(
        REDIS, CITY_CODE, os.getenv("MINPROF_REDIS_SINGLE_DB") == "true"
    )
TIME_ZONE = "Africa/Abidjan"
USE_TZ = True
WEB = Path(__file__).resolve().parents[3] / "apps/flutter/build/web"
MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
]
if PRODUCTION:
    MIDDLEWARE.insert(0, "django.middleware.common.CommonMiddleware")
    APPEND_SLASH = False
    MIDDLEWARE.extend(
        [
            "django.middleware.csrf.CsrfViewMiddleware",
            "django.middleware.clickjacking.XFrameOptionsMiddleware",
        ]
    )
WHITENOISE_ROOT = WEB if WEB.exists() else None
WHITENOISE_INDEX_FILE = True
DATA_UPLOAD_MAX_MEMORY_SIZE = 4000000
STATIC_URL = "/static/"
