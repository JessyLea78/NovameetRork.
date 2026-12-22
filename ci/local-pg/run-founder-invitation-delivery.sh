#!/usr/bin/env bash
# Disposable PostgreSQL integration + concurrency tests for migration 55.
# Never connects to Supabase or production.
set -euo pipefail
export PATH=/usr/lib/postgresql/17/bin:$PATH
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DATA=$(mktemp -d /tmp/novameet-founder-invite-pg.XXXXXX)
SOCK=$(mktemp -d /tmp/novameet-founder-invite-sock.XXXXXX)
PORT=${PGPORT_LOCAL:-5548}
LOG=$(mktemp /tmp/novameet-founder-invite-log.XXXXXX)
PG_STARTED=0
cleanup() {
  if [ "$PG_STARTED" = 1 ]; then pg_ctl -D "$DATA" -m immediate stop >/dev/null 2>&1 || true; fi
  rm -rf "$DATA" "$SOCK" "$LOG"
}
trap cleanup EXIT

initdb -D "$DATA" -U postgres -A trust >/dev/null
pg_ctl -D "$DATA" -o "-k $SOCK -p $PORT -c listen_addresses=''" -l "$LOG" start >/dev/null
PG_STARTED=1
createdb -h "$SOCK" -p "$PORT" -U postgres founder_invitation_delivery_test
PSQL=(psql -X -h "$SOCK" -p "$PORT" -U postgres -d founder_invitation_delivery_test -v ON_ERROR_STOP=1)
"${PSQL[@]}" -f "$ROOT/ci/local-pg/bootstrap.sql" >/dev/null
"${PSQL[@]}" -f "$ROOT/ci/local-pg/test_founder_invitation_delivery.sql"

# Concurrent duplicate sends to one target: advisory lock allows exactly one insert.
create_invite() {
  "${PSQL[@]}" -At -c "SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false); SELECT set_config('request.jwt.claim.role','authenticated',false); SELECT public.create_founder_invitation_for_user('77777777-7777-7777-7777-777777777777',NULL);" >"$1" 2>&1
}
OUT_A=$(mktemp /tmp/novameet-invite-create-a.XXXXXX)
OUT_B=$(mktemp /tmp/novameet-invite-create-b.XXXXXX)
create_invite "$OUT_A" & PID_A=$!
create_invite "$OUT_B" & PID_B=$!
STATUS_A=0; wait "$PID_A" || STATUS_A=$?
STATUS_B=0; wait "$PID_B" || STATUS_B=$?
if ! [[ ( "$STATUS_A" -eq 0 && "$STATUS_B" -ne 0 ) || ( "$STATUS_B" -eq 0 && "$STATUS_A" -ne 0 ) ]]; then
  echo "FAIL: concurrent sends statuses were $STATUS_A/$STATUS_B (expected one success and one duplicate rejection)"
  cat "$OUT_A" "$OUT_B"
  exit 1
fi
if [ "$("${PSQL[@]}" -At -c "SELECT count(*) FROM public.founder_invitations WHERE invited_user_id='77777777-7777-7777-7777-777777777777' AND used_at IS NULL AND refused_at IS NULL AND revoked_at IS NULL;")" != 1 ]; then
  echo "FAIL: concurrent sends created other than one pending invitation"
  exit 1
fi
echo "PASS: concurrent same-target sends create one invitation and reject the duplicate"

# Concurrent acceptance shares the same transaction lock as direct/other founder allocation.
get_invite() {
  "${PSQL[@]}" -At -c "SELECT id FROM public.founder_invitations WHERE invited_user_id='$1' AND used_at IS NULL AND refused_at IS NULL AND revoked_at IS NULL ORDER BY created_at DESC LIMIT 1;"
}
INV_A=$(get_invite 44444444-4444-4444-4444-444444444444)
INV_B=$(get_invite 55555555-5555-5555-5555-555555555555)
accept_invite() {
  local target="$1" invite="$2" output="$3"
  "${PSQL[@]}" -At -c "SELECT set_config('request.jwt.claim.sub','$target',false); SELECT set_config('request.jwt.claim.role','authenticated',false); SELECT public.accept_founder_invitation_v2('$invite');" >"$output" 2>&1
}
OUT_C=$(mktemp /tmp/novameet-invite-accept-c.XXXXXX)
OUT_D=$(mktemp /tmp/novameet-invite-accept-d.XXXXXX)
accept_invite 44444444-4444-4444-4444-444444444444 "$INV_A" "$OUT_C" & PID_C=$!
accept_invite 55555555-5555-5555-5555-555555555555 "$INV_B" "$OUT_D" & PID_D=$!
wait "$PID_C" || { cat "$OUT_C"; exit 1; }
wait "$PID_D" || { cat "$OUT_D"; exit 1; }
NUMBERS=$(grep -hoE '"founder_number"[[:space:]]*:[[:space:]]*[0-9]+' "$OUT_C" "$OUT_D" | grep -oE '[0-9]+$' | sort -n | paste -sd, -)
if [ "$NUMBERS" != '3,4' ]; then
  echo "FAIL: concurrent acceptance returned '$NUMBERS', expected 3,4"
  cat "$OUT_C" "$OUT_D"
  exit 1
fi
FINAL=$("${PSQL[@]}" -At -c "SELECT count(*)=2 AND count(DISTINCT founder_number)=2 AND min(founder_number)=3 AND max(founder_number)=4 FROM public.app_roles WHERE user_id IN ('44444444-4444-4444-4444-444444444444','55555555-5555-5555-5555-555555555555');")
if [ "$FINAL" != t ]; then echo "FAIL: concurrent acceptance did not persist unique #003/#004"; exit 1; fi
echo "PASS: concurrent acceptances allocate unique consecutive numbers 003/004"
rm -f "$OUT_A" "$OUT_B" "$OUT_C" "$OUT_D"
