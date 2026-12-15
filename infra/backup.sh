#!/usr/bin/env bash
# Export logique du seul schéma MINPROF. Les données ne transitent pas en clair sur disque.
set -euo pipefail
umask 077
: "${AGE_RECIPIENT:?Clé publique age requise}"
source "$(dirname "$0")/postgres-local.sh"
db=${MINPROF_DATABASE:-minprof_live}
[[ $db =~ ^[A-Za-z_][A-Za-z0-9_]{0,62}$ ]] || { echo "Base locale invalide." >&2; exit 2; }
directory=$(cd -- "${MINPROF_BACKUP_DIR:-.}" && pwd -P)
# Restreindre le schéma avant l’export pour ne pas sauvegarder un autre service.
[[ $(minprof_sql "$db" <<SQL
SELECT count(*) FROM pg_catalog.pg_tables
 WHERE schemaname='$schema' AND tablename IN
 ('django_migrations','core_session','core_presence','core_search','core_booking','core_event');
SQL
) == 6 ]] || { echo "Le schéma MINPROF est incomplet." >&2; exit 1; }
target="$directory/minprof-$(date -u +%Y%m%dT%H%M%SZ)-$(minprof_nonce).dump.age"
partial=$(mktemp "$directory/.minprof-XXXXXXXX.part")
trap 'rm -f -- "$partial"' EXIT
"${db_exec[@]}" pg_dump -U postgres --format=custom --no-owner --no-acl \
  --schema="$schema" --exclude-table-data="$schema.core_session" \
  --exclude-table-data="$schema.core_presence" --exclude-table-data="$schema.core_search" \
  --exclude-table-data="$schema.core_inboxdelivery" -d "$db" | age -r "$AGE_RECIPIENT" >"$partial"
# Publier un fichier complet sans jamais remplacer une archive existante.
ln -- "$partial" "$target"
printf '%s\n' "$target"
