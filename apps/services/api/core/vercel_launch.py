"""Production defaults limited to the canonical MINPROF Vercel deployment."""

from django.core.exceptions import ImproperlyConfigured

from .production import configure

HOST = "superprof-apps.vercel.app"


def launch(env):
    target = env.get("VERCEL_ENV")
    if target and target != "production":
        return "closed"
    if target != "production" or env.get("VERCEL_PROJECT_PRODUCTION_URL") != HOST:
        return "manual"
    if env.get("MINPROF_ENV") not in (None, "", "production"):
        return "closed"
    secret = env.get("DJANGO_SECRET", "")
    if len(secret.strip()) < 50 or len(set(secret)) < 15 or secret.startswith("django-insecure-"):
        return "signing_required"
    if env.get("MINPROF_DB_SCHEMA") != "minprof" or not env.get("DATABASE_URL"):
        return "configuration_required"
    options = {
        "MINPROF_ALLOWED_HOSTS": HOST,
        "MINPROF_TRUST_PROXY": "true",
        "MINPROF_OPEN": "true",
        "MINPROF_CITY": "abidjan",
    }
    # Never override an explicit closure or replace secrets.
    for name, value in options.items():
        env.setdefault(name, value)
    try:
        hosts, _, _ = configure(env)
    except ImproperlyConfigured:
        return "configuration_required"
    if HOST not in hosts or env["MINPROF_TRUST_PROXY"] != "true":
        return "configuration_required"
    env["MINPROF_ENV"] = "production"
    return "production"
