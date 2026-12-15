"""Entrée HTTP uniquement. Aucun réglage de développement sur Vercel."""

import ctypes
import os
import platform
import certifi
from pathlib import Path

try:
    ctypes.CDLL("libexpat.so.1")
except OSError:
    arch = platform.machine()
    library = Path(__file__).with_name("native") / f"expat-{arch}.so"
    if not library.is_file():
        raise RuntimeError("Expat absent du paquet.")
    ctypes.CDLL(str(library), mode=ctypes.RTLD_GLOBAL)

import fiona  # Charge les dépendances natives de GDAL dans l'ordre du wheel.
from django.core.wsgi import get_wsgi_application
from django.http import JsonResponse
from django.urls import path, re_path
from django.views.decorators.http import require_safe

wheel = Path(fiona.__file__).resolve().parent
os.environ["PROJ_DATA"] = str(wheel / "proj_data")
os.environ["GDAL_DATA"] = str(wheel / "gdal_data")
native = wheel.parent / "fiona.libs"
GDAL_LIBRARY_PATH = str(next(native.glob("libgdal-*.so*")))
GEOS_LIBRARY_PATH = str(next(native.glob("libgeos_c-*.so*")))
os.environ.setdefault("SSL_CERT_FILE", certifi.where())
from core.vercel_launch import launch

launch_state = launch(os.environ)
configured = launch_state == "production" or (
    launch_state == "manual" and os.getenv("MINPROF_ENV") == "production"
)
if configured:
    from core.settings import *

    if os.getenv("MINPROF_TRUST_PROXY") != "true":
        raise RuntimeError("Activer MINPROF_TRUST_PROXY sur Vercel.")
    WHITENOISE_ROOT = None
else:
    # Cette configuration ne charge ni modèles, ni identifiants, ni base locale.
    from secrets import token_urlsafe

    SECRET_KEY = token_urlsafe(64)
    INSTALLED_APPS = []
    MIDDLEWARE = ["django.middleware.security.SecurityMiddleware"]

ROOT_URLCONF = __name__
os.environ["DJANGO_SETTINGS_MODULE"] = __name__
app = get_wsgi_application()

from django.contrib.gis.geos import Point
from django.contrib.gis.gdal import SpatialReference
from core.gazetteer import catalog

# Échec visible du déploiement si le moteur SIG ou le catalogue manque.
if Point(0, 0).empty or SpatialReference(4326).srid != 4326 or not catalog()[0]:
    raise RuntimeError("Initialisation géographique impossible.")


@require_safe
def health(request):
    payload = {
        "service": "MINPROF",
        "runtime": "django",
        "status": "configured" if configured else "configuration_required",
    }
    payload["registration"] = (
        "open" if configured and os.getenv("MINPROF_OPEN") == "true" else "closed"
    )
    if not configured:
        from core.neon_health import status

        from core.service_health import services

        payload["database"] = status()
        payload.update(services())
        if launch_state in ("signing_required", "configuration_required"):
            payload["registration"] = launch_state
    return JsonResponse(payload)


def unavailable(request):
    return JsonResponse({"detail": "Service en préparation."}, status=503)


urlpatterns = [path("api/health", health)]
if configured:
    from core.urls import urlpatterns as api_patterns

    if os.getenv("MINPROF_OPEN") == "true":
        urlpatterns.extend(api_patterns)
if not configured or os.getenv("MINPROF_OPEN") != "true":
    urlpatterns.append(re_path(r"^api/v1/(?!auth/demo/?$)", unavailable))

if launch_state == "production" and os.getenv("MINPROF_OPEN") == "true":
    from core.initial_admin import state
    urlpatterns.append(path("api/initial-staff", state))
