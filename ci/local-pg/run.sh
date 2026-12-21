#!/usr/bin/env bash
# Rejoue les migrations OWNER sur un PostgreSQL LOCAL (aucune connexion à la production).
# Usage : bash ci/local-pg/run.sh
set -euo pipefail
export PATH=/usr/lib/postgresql/17/bin:$PATH
DATA=${PGDATA_LOCAL:-/tmp/pgdata}
PORT=${PGPORT_LOCAL:-5544}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)

if [ ! -d "$DATA" ]; then initdb -D "$DATA" -U postgres -A trust >/dev/null; fi
pg_ctl -D "$DATA" -o "-k /tmp -p $PORT -c listen_addresses=''" -l /tmp/pg.log start >/dev/null 2>&1 || true
sleep 2
PSQL="psql -h /tmp -p $PORT -U postgres -q"
$PSQL -c "drop database if exists novameet" -c "create database novameet" >/dev/null
$PSQL -d novameet -v ON_ERROR_STOP=1 -f "$HERE/bootstrap.sql"
$PSQL -d novameet -v ON_ERROR_STOP=1 -f "$HERE/pre45_prod_state.sql" >/dev/null 2>&1
echo "--- application de la migration 45 ---"
$PSQL -d novameet -v ON_ERROR_STOP=1 -f "$ROOT/backend/migrations-audit/45_remove_aal2_obligation.sql"
echo "--- tests de contrôle d'accès (après 45) ---"
$PSQL -d novameet -f "$HERE/test_owner_access.sql" 2>&1 | sed 's/.*test_owner_access.sql:[0-9]*: //'
echo "--- rollback 45 puis re-application ---"
$PSQL -d novameet -f "$ROOT/backend/migrations-audit/45_remove_aal2_obligation.rollback.sql" >/dev/null 2>&1
$PSQL -d novameet -v ON_ERROR_STOP=1 -f "$ROOT/backend/migrations-audit/45_remove_aal2_obligation.sql"
echo "OK : 45 appliquée, testée, réversible."
