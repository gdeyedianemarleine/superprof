#!/usr/bin/env bash
# Crée une base distincte et refuse de réutiliser une base existante.
set -euo pipefail
: "${AGE_KEY_FILE:?Chemin de la clé privée age requis}"
target="controle_$(date -u +%Y%m%d%H%M%S)"
docker compose exec -T db createdb -U postgres "$target"
age -d -i "$AGE_KEY_FILE" "$1" | docker compose exec -T db pg_restore --no-owner -e -U postgres -d "$target"
docker compose exec -T db psql -U postgres -d "$target" -c 'SELECT count(*) AS presences FROM core_presence'
printf '%s\n' "$target"
