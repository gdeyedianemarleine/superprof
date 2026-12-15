"""Initialisation explicite d'une base Neon vide, sans exposer le DSN."""

import os
import secrets
import sys

import psycopg
from core.production import neon_database, direct_database, isolated_database


class SetupError(ValueError):
    """Messages fixes, sans identifiants ni URL."""


def target(value):
    db = neon_database(value.strip())
    if db["NAME"] != "neondb":
        raise SetupError("La base sélectionnée doit être neondb.")
    return direct_database(db)


def prepare(db, initialize, isolated=False):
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
            cur.execute("""SELECT EXISTS (
                SELECT FROM pg_class WHERE relnamespace='public'::regnamespace
                AND (left(relname, 5)='core_' OR left(relname, 7)='django_')
            ), to_regnamespace('minprof') IS NOT NULL""")
            conflict, exists = cur.fetchone()
            if isolated:
                if conflict or installed != {"postgis", "btree_gist"}:
                    raise SetupError("Isolation impossible ou extensions manquantes.")
                if initialize:
                    if exists:
                        raise SetupError("Initialisation refusée, schéma déjà présent.")
                    cur.execute("CREATE SCHEMA minprof")
                elif not exists:
                    print("Contrôle MINPROF - nouveau schéma possible.")
                    return
            if not initialize:
                schema = "minprof" if isolated else "public"
                cur.execute(
                    "SELECT to_regclass(%s) IS NOT NULL",
                    (schema + ".django_migrations",),
                )
                if cur.fetchone()[0]:
                    verify(cur, schema)
                elif isolated:
                    raise SetupError("Installation incomplète.")
                return
            if not isolated:
                if count or exists:
                    raise SetupError("Base déjà utilisée.")
                cur.execute("CREATE EXTENSION IF NOT EXISTS postgis")
                cur.execute("CREATE EXTENSION IF NOT EXISTS btree_gist")

    if isolated:
        isolated_database(db)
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
    if isolated:
        from django.db import connection

        with connection.cursor() as cur:
            cur.execute("SELECT current_schema()")
            if cur.fetchone()[0] != "minprof":
                raise SetupError("Schéma isolé inaccessible.")
    call_command("migrate", interactive=False, verbosity=0)
    call_command("check_launch", database_only=True)
    call_command("import_subjects")
    print("Initialisation terminée.")


def verify(cur, schema):
    from psycopg import sql

    cur.execute(
        sql.SQL(
            "SELECT EXISTS (SELECT FROM {}.django_migrations WHERE app='core' AND name='0037_subscription_permissions')"
        ).format(sql.Identifier(schema))
    )
    if not cur.fetchone()[0]:
        raise SetupError("Migration 0037 manquante.")
    cur.execute(
        sql.SQL("""SELECT
      (SELECT count(*) FROM {0}.core_subject WHERE active),
      EXISTS(SELECT FROM {0}.core_account WHERE fixture)
      OR EXISTS(SELECT FROM {0}.core_servicezone WHERE fixture)
      OR EXISTS(SELECT FROM {0}.core_searchcoverage WHERE fixture)""").format(
            sql.Identifier(schema)
        )
    )
    subjects, fixtures = cur.fetchone()
    if fixtures:
        raise SetupError("Données de test détectées.")
    print(
        f"Contrôle MINPROF - migration 0037, matières actives {subjects}, aucune donnée marquée fictive."
    )


if __name__ == "__main__":
    if sys.argv[1:] not in (["audit"], ["init"], ["audit-isolated"], ["init-isolated"]):
        sys.exit("Choisir audit ou init.")
    if not os.environ.get("NEON_DIRECT_URL"):
        sys.exit("Secret NEON_DIRECT_URL absent.")
    try:
        prepare(
            target(os.environ.pop("NEON_DIRECT_URL")),
            sys.argv[1].startswith("init"),
            sys.argv[1].endswith("-isolated"),
        )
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
