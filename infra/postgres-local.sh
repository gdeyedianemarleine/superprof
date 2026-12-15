# Commun aux commandes de contrôle PostgreSQL Docker de MINPROF.
# Aucune URL distante n’est traduite en paramètres de ligne de commande.
if [[ -n ${DATABASE_URL:-} ]]; then
  echo "Ces commandes ciblent PostgreSQL local. Pour Neon, utiliser la restauration sur branche isolée." >&2
  exit 2
fi
schema=${MINPROF_DB_SCHEMA:-public}
[[ $schema == public || $schema == minprof ]] || { echo "Schéma non pris en charge." >&2; exit 2; }
if [[ -n ${MINPROF_DB_CONTAINER:-} ]]; then
  [[ $MINPROF_DB_CONTAINER =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || exit 2
  db_exec=(docker exec -i "$MINPROF_DB_CONTAINER")
else
  db_exec=(docker compose exec -T db)
fi

minprof_sql() {
  "${db_exec[@]}" psql -X -qAt -v ON_ERROR_STOP=1 -U postgres -d "$1"
}

minprof_nonce() {
  od -An -N8 -tx1 /dev/urandom | tr -d ' \n'
}
