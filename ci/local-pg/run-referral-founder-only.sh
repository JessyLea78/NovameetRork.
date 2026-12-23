#!/usr/bin/env bash
# Disposable local PostgreSQL test for founder-only referral attribution.
# This never reads or writes Supabase/production.
set -euo pipefail
export PATH=/usr/lib/postgresql/17/bin:$PATH
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DATA=$(mktemp -d /tmp/novameet-referral-pg.XXXXXX)
SOCK=$(mktemp -d /tmp/novameet-referral-sock.XXXXXX)
PORT=${PGPORT_LOCAL:-5547}
LOG=$(mktemp /tmp/novameet-referral-log.XXXXXX)
PG_STARTED=0
cleanup() {
  if [ "$PG_STARTED" = 1 ]; then pg_ctl -D "$DATA" -m immediate stop >/dev/null 2>&1 || true; fi
  rm -rf "$DATA" "$SOCK" "$LOG"
}
trap cleanup EXIT

cd "$ROOT"
initdb -D "$DATA" -U postgres -A trust >/dev/null
pg_ctl -D "$DATA" -o "-k $SOCK -p $PORT -c listen_addresses=''" -l "$LOG" start >/dev/null
PG_STARTED=1
createdb -h "$SOCK" -p "$PORT" -U postgres novameet_referral_test
psql -X -h "$SOCK" -p "$PORT" -U postgres -d novameet_referral_test \
  -v ON_ERROR_STOP=1 -f ci/local-pg/bootstrap.sql >/dev/null
psql -X -h "$SOCK" -p "$PORT" -U postgres -d novameet_referral_test \
  -v ON_ERROR_STOP=1 -f ci/local-pg/test_referral_founder_only.sql
python3 ci/local-pg/test_ios_referral_wiring.py

echo "PASS: founder-only database and iOS referral wiring checks completed locally"
