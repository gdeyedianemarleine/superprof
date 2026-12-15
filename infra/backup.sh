#!/usr/bin/env bash
# Depuis la racine. Fournir le destinataire age en variable AGE_RECIPIENT.
set -euo pipefail
umask 077
: "${AGE_RECIPIENT:?Clé publique age requise}"
target="minprof-$(date -u +%Y%m%dT%H%M%SZ).dump.age"
docker compose exec -T db pg_dump -U postgres -Fc --exclude-table-data=core_session --exclude-table-data=core_presence --exclude-table-data=core_search "${MINPROF_DATABASE:-minprof_live}" | age -r "$AGE_RECIPIENT" -o "$target"
printf '%s\n' "$target"
