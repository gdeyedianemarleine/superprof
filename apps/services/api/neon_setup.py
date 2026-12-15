"""Initialisation explicite d'une base Neon vide, sans exposer le DSN."""

import os
import re
import secrets
import sys

import psycopg
from core.production import neon_database


class SetupError(ValueError):
    """Messages fixes, sans identifiants ni URL."""


def target(value):
    db = neon_database(value.strip())
    if db["NAME"] != "neondb":
        raise SetupError("La base sélectionnée doit être neondb.")
    if db["DISABLE_SERVER_SIDE_CURSORS"]:
        label, domain = db["HOST"].split(".", 1)
        if not re.fullmatch(r"ep-[a-z0-9-]+-pooler", label):
            raise SetupError("Adresse directe Neon requise.")
        # Même endpoint Neon et même branche, sans PgBouncer pour les DDL.
        db["HOST"] = label.removesuffix("-pooler") + "." + domain
        db["DISABLE_SERVER_SIDE_CURSORS"] = False
        print("Diagnostic Neon - connexion directe dérivée du pooler.")
    return db


def prepare(db, initialize):
    with psycopg.connect(
        host=db["HOST"],
        port=db["PORT"],
        dbname=db["NAME"],
        user=db["USER"],
        password=db["PASSWORD"],
        **db["OPTIONS"],
    ) as conn:
        if not initialize:
            conn.read_only = True
        with conn.cursor() as cur:
            cur.execute("SELECT current_database(), current_schema()")
            if cur.fetchone() != (db["NAME"], "public"):
                raise SetupError("Base ou schéma inattendu.")
            cur.execute("""
                SELECT count(*) FROM pg_class c
                WHERE c.relnamespace = 'public'::regnamespace
                  AND c.relkind IN ('r','p','f','v','m','S')
                  AND NOT EXISTS (
                    SELECT FROM pg_depend d WHERE d.classid='pg_class'::regclass
                      AND d.objid=c.oid AND d.deptype='e'
                  )
            """)
            count = cur.fetchone()[0]
            print(f"Relations publiques hors extensions : {count}")
            cur.execute(
                "SELECT extname FROM pg_extension WHERE extname IN ('postgis','btree_gist')"
            )
            installed = {r[0] for r in cur.fetchall()}
            for ext in ("postgis", "btree_gist"):
                print(ext, "installée" if ext in installed else "absente")
            if not initialize:
                cur.execute(
                    "SELECT to_regclass('public.django_migrations') IS NOT NULL"
                )
                if cur.fetchone()[0]:
                    cur.execute(
                        "SELECT EXISTS (SELECT 1 FROM public.django_migrations WHERE app='core' AND name='0022_service_zones')"
                    )
                    if cur.fetchone()[0]:
                        cur.execute(
                            """SELECT
                          (SELECT count(*) FROM public.core_subject WHERE active),
                          EXISTS(SELECT FROM public.core_account WHERE fixture)
                          OR EXISTS(SELECT FROM public.core_servicezone WHERE fixture)
                          OR EXISTS(SELECT FROM public.core_searchcoverage WHERE fixture)"""
                        )
                        subjects, fixtures = cur.fetchone()
                        print(
                            f"Contrôle MINPROF - migration 0022, matières actives {subjects}, données de test {fixtures}"
                        )
                        if fixtures:
                            raise SetupError("Données de test détectées.")
                return
            if count:
                raise SetupError("Schéma public déjà utilisé.")
            cur.execute("CREATE EXTENSION IF NOT EXISTS postgis")
            cur.execute("CREATE EXTENSION IF NOT EXISTS btree_gist")

    import django
    from django.conf import settings
    from django.core.management import call_command

    settings.configure(
        SECRET_KEY=secrets.token_urlsafe(64),
        INSTALLED_APPS=["django.contrib.contenttypes", "django.contrib.gis", "core"],
        DATABASES={
            "default": dict(db, ENGINE="django.contrib.gis.db.backends.postgis")
        },
        USE_TZ=True,
        TIME_ZONE="Africa/Abidjan",
        TESTING=False,
        PRODUCTION=True,
        EXTERNAL=True,
        DEFAULT_AUTO_FIELD="django.db.models.BigAutoField",
    )
    django.setup()
    call_command("migrate", interactive=False, verbosity=0)
    call_command("check_launch", database_only=True)
    call_command("import_subjects")
    print("Initialisation terminée.")


if __name__ == "__main__":
    if sys.argv[1:] not in (["audit"], ["init"]):
        sys.exit("Choisir audit ou init.")
    if not os.environ.get("NEON_DIRECT_URL"):
        sys.exit("Secret NEON_DIRECT_URL absent.")
    try:
        prepare(target(os.environ.pop("NEON_DIRECT_URL")), sys.argv[1] == "init")
    except SetupError as error:
        sys.exit(f"Diagnostic Neon - {error}")
    except psycopg.OperationalError as error:
        message = str(error).lower()
        causes = (
            "password authentication failed",
            "authentication failed",
            "password is incorrect",
            "channel binding",
            "certificate verify failed",
            "root certificate",
            "private key",
            "does not match host",
            "not allowed",
            "ip address",
            "not permitted",
            "could not translate",
            "name or service not known",
            "failed to resolve",
            "timeout",
            "timed out",
            "connection refused",
            "endpoint is disabled",
            "endpoint not found",
            "does not exist",
            "quota",
            "could not open",
            "permission denied",
            "home directory",
            "not supported",
            "ssl error",
            "insecure",
            "closed the connection",
            "network is unreachable",
            "fatal",
        )
        cause = next((v for v in causes if v in message), "connexion indisponible")
        sys.exit(f"Diagnostic Neon - {cause}")
    except Exception as error:
        # Les messages du pilote peuvent contenir une partie de la connexion.
        sys.exit(
            f"Échec ({type(error).__name__}). Vérifier la connexion directe, les droits et le schéma public vide avant toute initialisation."
        )
