#!/usr/bin/env bash
set -euo pipefail
docker compose exec -T api celery -A core.worker:app inspect ping --timeout=5
docker compose exec -T db psql -v ON_ERROR_STOP=1 -U postgres "${MINPROF_DATABASE:-minprof_live}" <<'SQL'
DO $$
BEGIN
 IF EXISTS (SELECT 1 FROM core_presence WHERE expires < now()-interval '2 minutes')
 OR EXISTS (SELECT 1 FROM core_booking WHERE state IN ('En attente','Contre-proposition') AND deadline < now()-interval '2 minutes')
 OR EXISTS (SELECT 1 FROM core_reminder WHERE due < now()-interval '2 minutes')
 THEN RAISE EXCEPTION 'Retard de purge ou de rappel'; END IF;
END $$;
SQL
docker compose exec -T api python manage.py check_services
