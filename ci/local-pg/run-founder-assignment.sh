#!/usr/bin/env bash
# Disposable PostgreSQL 17 integration test for direct founder assignment.
# Creates a separate local cluster/database; never connects to Supabase or production.
set -euo pipefail
export PATH=/usr/lib/postgresql/17/bin:$PATH
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DATA=$(mktemp -d /tmp/novameet-founder-pg.XXXXXX)
SOCK=$(mktemp -d /tmp/novameet-founder-sock.XXXXXX)
PORT=${PGPORT_LOCAL:-5546}
LOG=$(mktemp /tmp/novameet-founder-log.XXXXXX)
PG_STARTED=0
cleanup() {
  if [ "$PG_STARTED" = 1 ]; then pg_ctl -D "$DATA" -m immediate stop >/dev/null 2>&1 || true; fi
  rm -rf "$DATA" "$SOCK" "$LOG"
}
trap cleanup EXIT

initdb -D "$DATA" -U postgres -A trust >/dev/null
pg_ctl -D "$DATA" -o "-k $SOCK -p $PORT -c listen_addresses=''" -l "$LOG" start >/dev/null
PG_STARTED=1
PSQL=(psql -X -h "$SOCK" -p "$PORT" -U postgres -v ON_ERROR_STOP=1)
createdb -h "$SOCK" -p "$PORT" -U postgres founder_assignment_test
"${PSQL[@]}" -d founder_assignment_test -f "$ROOT/ci/local-pg/bootstrap.sql" >/dev/null
"${PSQL[@]}" -d founder_assignment_test -f "$ROOT/ci/local-pg/test_founder_assignment.sql"

# Two concurrent OWNER calls must serialize and receive distinct consecutive numbers.
run_assignment() {
  local target="$1" output="$2"
  "${PSQL[@]}" -At -d founder_assignment_test -c \
    "SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false); SELECT set_config('request.jwt.claim.role','authenticated',false); SELECT public.assign_personal_founder('$target');" \
    >"$output" 2>&1
}
OUT_A=$(mktemp /tmp/novameet-founder-a.XXXXXX)
OUT_B=$(mktemp /tmp/novameet-founder-b.XXXXXX)
cleanup_outputs() { rm -f "$OUT_A" "$OUT_B"; }
trap 'cleanup_outputs; cleanup' EXIT
run_assignment 66666666-6666-6666-6666-666666666666 "$OUT_A" & PID_A=$!
run_assignment 77777777-7777-7777-7777-777777777777 "$OUT_B" & PID_B=$!
if ! wait "$PID_A"; then cat "$OUT_A"; exit 1; fi
if ! wait "$PID_B"; then cat "$OUT_B"; exit 1; fi
NUMBERS=$(grep -hE '^[0-9]+$' "$OUT_A" "$OUT_B" | sort -n | paste -sd, -)
if [ "$NUMBERS" != '2,3' ]; then
  echo "FAIL: concurrent calls returned '$NUMBERS', expected '2,3'"
  cat "$OUT_A" "$OUT_B"
  exit 1
fi
echo "PASS: concurrent calls serialized; distinct numbers $NUMBERS"

FINAL=$(${PSQL[@]} -At -d founder_assignment_test -c \
  "SELECT count(*) FILTER (WHERE user_id IN ('66666666-6666-6666-6666-666666666666','77777777-7777-7777-7777-777777777777') AND role='founder') = 2 AND array_agg(founder_number ORDER BY founder_number) FILTER (WHERE user_id IN ('66666666-6666-6666-6666-666666666666','77777777-7777-7777-7777-777777777777') AND role='founder') = ARRAY[2,3]::integer[] FROM public.app_roles;")
if [ "$FINAL" != 't' ]; then
  echo "FAIL: concurrent assignments missing from table; assertion result: $FINAL"
  exit 1
fi
echo "PASS: both concurrently selected members are immediately present in app_roles with numbers 002/003"

# Verify the paired rollback parses/applies in the disposable database only.
"${PSQL[@]}" -d founder_assignment_test -f "$ROOT/backend/migrations-audit/53_direct_founder_assignment.rollback.sql" >/dev/null
ROLLBACK_CHECK=$(${PSQL[@]} -At -d founder_assignment_test -c \
  "SELECT pg_get_function_result('public.assign_personal_founder(uuid)'::regprocedure) || '|' || (position('VALUES (p_user, ''founder'', 2)' in (SELECT prosrc FROM pg_proc WHERE oid='public.assign_personal_founder(uuid)'::regprocedure)) > 0);")
if [ "$ROLLBACK_CHECK" != 'void|true' ]; then
  echo "FAIL: rollback verification returned '$ROLLBACK_CHECK'"
  exit 1
fi
echo "PASS: paired rollback applies cleanly in the disposable database"
