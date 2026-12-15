"""Vérification limitée à la préouverture, sans données de compte ni DSN public."""

import os
from threading import Lock
from time import monotonic

import psycopg
from django.core.exceptions import ImproperlyConfigured

from .production import isolated_database, neon_database

_lock = Lock()
_expires = 0
_result = None


def check():
    url = os.getenv("DATABASE_URL")
    if not url or os.getenv("MINPROF_DB_SCHEMA") != "minprof":
        return "configuration_required"
    try:
        db = isolated_database(neon_database(url.strip()))
        if db["NAME"] != "neondb":
            return "configuration_required"
        with psycopg.connect(
            host=db["HOST"],
            port=db["PORT"],
            dbname=db["NAME"],
            user=db["USER"],
            password=db["PASSWORD"],
            **db["OPTIONS"]
        ) as conn:
            conn.read_only = True
            with conn.cursor() as cur:
                cur.execute("SET LOCAL statement_timeout = '4s'")
                cur.execute("""
                    SELECT current_schema() = 'minprof'
                      AND EXISTS (SELECT FROM minprof.django_migrations
                                  WHERE app='core' AND name='0037_subscription_permissions')
                      AND EXISTS (SELECT FROM minprof.core_subject WHERE active)
                      AND (SELECT count(*) FROM pg_extension
                           WHERE extname IN ('postgis', 'btree_gist')) = 2
                """)
                return "ready" if cur.fetchone()[0] else "incomplete"
    except ImproperlyConfigured:
        return "configuration_required"
    except psycopg.Error:
        return "unavailable"


def status():
    global _expires, _result
    with _lock:
        if monotonic() >= _expires:
            _result = check()
            _expires = monotonic() + 300
        return _result
