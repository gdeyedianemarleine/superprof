#!/usr/bin/env bash
# Seulement pour une archive de provenance vérifiée. Toujours vers une base neuve isolée.
set -euo pipefail
umask 077
: "${AGE_KEY_FILE:?Chemin de la clé privée age requis}"
source "$(dirname "$0")/postgres-local.sh"
[[ $# == 1 && -s $1 && -r $AGE_KEY_FILE ]] || { echo "Archive ou clé inaccessible." >&2; exit 2; }
# Valider la totalité du flux chiffré avant de créer la base.
age -d -i "$AGE_KEY_FILE" <"$1" >/dev/null
target="controle_$(minprof_nonce)"
[[ $target =~ ^controle_[a-f0-9]{16}$ ]] || exit 2
"${db_exec[@]}" createdb -U postgres --template=template0 "$target"
cleanup_failed_restore() {
  "${db_exec[@]}" dropdb -U postgres "$target" || echo "Vérifier la base temporaire $target." >&2
}
trap cleanup_failed_restore EXIT
minprof_sql "$target" <<SQL
REVOKE CONNECT ON DATABASE $target FROM PUBLIC;
CREATE SCHEMA IF NOT EXISTS $schema;
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS btree_gist;
SQL
age -d -i "$AGE_KEY_FILE" <"$1" | "${db_exec[@]}" pg_restore --no-owner --no-acl \
  --schema="$schema" --single-transaction --exit-on-error -U postgres -d "$target"
minprof_sql "$target" <<SQL
BEGIN;
SET LOCAL search_path TO $schema;
DO \$check\$
BEGIN
  IF EXISTS (SELECT 1 FROM core_session) OR EXISTS (SELECT 1 FROM core_presence)
    OR EXISTS (SELECT 1 FROM core_search) OR NOT EXISTS (SELECT 1 FROM django_migrations WHERE app='core') THEN
    RAISE EXCEPTION 'Contrôle de restauration MINPROF en échec';
  END IF;
  UPDATE core_booking SET pin='', pin_end=NULL WHERE pin<>'' OR pin_end IS NOT NULL;
  IF to_regclass('core_inboxdelivery') IS NOT NULL THEN
    DELETE FROM core_inboxdelivery;
  END IF;
  IF to_regclass('core_guardiangrant') IS NOT NULL THEN
    UPDATE core_guardiangrant SET revoked=true, secret=NULL WHERE recipient_id IS NULL;
  END IF;
  IF to_regclass('core_tutorinvite') IS NOT NULL THEN
    UPDATE core_tutorinvite SET state='cancelled', version=version+1 WHERE state='pending';
  END IF;
  IF to_regclass('core_tutorlink') IS NOT NULL THEN
    UPDATE core_tutorlink SET fingerprint=NULL, encrypted='', version=version+1 WHERE fingerprint IS NOT NULL;
  END IF;
END
\$check\$;
COMMIT;
SQL
trap - EXIT
printf '%s\n' "$target"
