#!/usr/bin/env bash
# Exercice facultatif sur le conteneur de test local déjà démarré.
# PYTHON désigne l’interpréteur équipé des dépendances Django de MINPROF.
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")/.."

fail() { printf '%s\n' "$1" >&2; exit 1; }
[[ ${MINPROF_ENV:-test} != production && -z ${DATABASE_URL:-} ]] ||
  fail "Utilisez un environnement local de test."
export DOCKER_HOST=unix:///var/run/docker.sock
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export MINPROF_DB_CONTAINER=minprof-db MINPROF_DB_SCHEMA="${MINPROF_TEST_SCHEMA:-public}"
source infra/postgres-local.sh
python=${PYTHON:-python3}
for tool in docker age age-keygen "$python"; do
  command -v "$tool" >/dev/null || fail "Outil manquant — $tool"
done
[[ $("${db_exec[@]}" postgres --version) == 'postgres (PostgreSQL) 17.'* ]] ||
  fail "Le conteneur local minprof-db doit utiliser PostgreSQL 17."
port=$(docker port minprof-db 5432/tcp | awk -F: '
  $1 == "127.0.0.1" || $1 == "0.0.0.0" { if (!local_port) local_port=$2 }
  END { print local_port }')
[[ $port =~ ^[0-9]{1,5}$ && $port -ge 1 && $port -le 65535 ]] ||
  fail "Le port PostgreSQL du conteneur doit être disponible sur la boucle locale."

work=$(mktemp -d /tmp/minprof-recovery.XXXXXXXXXX)
source_db=''
restored=''
unexpected=''
cleanup() {
  local status=$? db
  trap - EXIT
  for db in "$unexpected" "$restored"; do
    [[ $db =~ ^controle_[a-f0-9]{16}$ ]] || continue
    "${db_exec[@]}" dropdb -U postgres "$db" || status=1
  done
  if [[ $source_db =~ ^minprof_recovery_[a-f0-9]{16}$ ]]; then
    "${db_exec[@]}" dropdb -U postgres "$source_db" || status=1
  fi
  rm -rf -- "${work:?}" || status=1
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

candidate="minprof_recovery_$(minprof_nonce)"
[[ $candidate =~ ^minprof_recovery_[a-f0-9]{16}$ ]] || fail "Nom de test invalide."
"${db_exec[@]}" createdb -U postgres --template=template0 "$candidate"
# N'enregistrer le nom à supprimer qu’après réussite de createdb.
source_db=$candidate
if [[ $schema == minprof ]]; then
  minprof_sql "$source_db" <<'SQL'
CREATE EXTENSION postgis;
CREATE EXTENSION btree_gist;
CREATE SCHEMA minprof;
SQL
fi
(
  unset PGSERVICE PGSERVICEFILE PGOPTIONS
  export PGOPTIONS="-c search_path=$schema,public"
  export MINPROF_ENV=test MINPROF_CITY=abidjan DJANGO_SETTINGS_MODULE=core.settings
  export DB_NAME="$source_db" DB_HOST=127.0.0.1 PGHOSTADDR=127.0.0.1 PGPORT="$port"
  export PGCONNECT_TIMEOUT=5 DB_PASSWORD="${MINPROF_TEST_DB_PASSWORD:-local}"
  export SMS_MODE=disabled JEKO_ENABLED=0 MINPROF_SMTP_EXTERNAL=false
  "$python" apps/services/api/manage.py migrate core 0044 --noinput --verbosity 0
  "$python" apps/services/api/manage.py import_subjects >/dev/null
)

snapshot() {
  minprof_sql "$1" <<SQL
SELECT 'migration', app, name, extract(epoch FROM applied)
  FROM $schema.django_migrations ORDER BY app, name;
SELECT 'extension', extname, extversion FROM pg_catalog.pg_extension ORDER BY extname;
SELECT 'subjects', count(*) FROM $schema.core_subject WHERE active;
SELECT 'rows', (SELECT count(*) FROM $schema.core_account),
               (SELECT count(*) FROM $schema.core_booking),
               (SELECT count(*) FROM $schema.core_session),
               (SELECT count(*) FROM $schema.core_presence),
               (SELECT count(*) FROM $schema.core_search),
               (SELECT count(*) FROM $schema.core_inboxdelivery);
SQL
}
snapshot "$source_db" >"$work/source"
for expected in 'migration|core|0044_lesson_extensions|' 'extension|postgis|' 'extension|btree_gist|'; do
  grep -Fq "$expected" "$work/source" || fail "Migration ou extension manquante."
done
grep -Eq '^subjects[|][1-9][0-9]*$' "$work/source" || fail "Catalogue des matières absent."
grep -Fxq 'rows|0|0|0|0|0|0' "$work/source" || fail "Base de test non vide."

export AGE_KEY_FILE="$work/identity"
age-keygen -o "$AGE_KEY_FILE" 2>/dev/null
recipient=$(age-keygen -y "$AGE_KEY_FILE")
archive=$(AGE_RECIPIENT="$recipient" MINPROF_DATABASE="$source_db" \
  MINPROF_BACKUP_DIR="$work" bash infra/backup.sh)
[[ ${archive%/*} == "$work" && -s $archive && ! -L $archive ]] ||
  fail "Chemin d’archive inattendu."
# Sur une base vide, les comptages seuls ne prouvent pas les exclusions.
age -d -i "$AGE_KEY_FILE" <"$archive" | (
  "${db_exec[@]}" pg_restore --list >"$work/manifest" || exit 1
  # La liste ne consomme que l’en-tête. Laisser age authentifier le flux entier.
  cat >/dev/null
)
grep -Fq " TABLE DATA $schema django_migrations " "$work/manifest" ||
  fail "Historique des migrations absent de l’archive."
if grep -Eq " TABLE DATA ${schema} core_(session|presence|search|inboxdelivery) " "$work/manifest"; then
  fail "L’archive inclut une table de données temporaires."
fi

result=$(bash infra/restore.sh "$archive")
[[ $result =~ ^controle_[a-f0-9]{16}$ ]] || fail "Nom de restauration invalide."
restored=$result
snapshot "$restored" >"$work/restored"
diff -u "$work/source" "$work/restored"

mkdir "$work/altered"
broken="$work/altered/${archive##*/}"
"$python" -I - "$archive" "$broken" <<'PY'
from pathlib import Path
import sys

data = bytearray(Path(sys.argv[1]).read_bytes())
data[-1] ^= 1
Path(sys.argv[2]).write_bytes(data)
PY
if result=$(bash infra/restore.sh "$broken" 2>"$work/rejection"); then
  unexpected=$result
  fail "L’archive altérée a été acceptée."
fi
[[ -z $result ]] || fail "Un nom de base a été émis lors du refus."
printf '%s\n' "Restauration locale vérifiée, archive altérée refusée."
