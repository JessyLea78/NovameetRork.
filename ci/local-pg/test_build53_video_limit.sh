#!/usr/bin/env bash
# Isolated PostgreSQL 17 smoke/regression test for proposed migration 65 only.
# This script never contains or uses a Supabase URL/key and must not target a remote DB.
set -euo pipefail
export PATH=/usr/lib/postgresql/17/bin:$PATH
DATA=${PGDATA_LOCAL:-/tmp/pgdata}
PORT=${PGPORT_LOCAL:-5544}
DB=${BUILD53_TEST_DB:-novameet_build53_video_limit}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
if ! pg_isready -h /tmp -p "$PORT" >/dev/null 2>&1; then
  if [ ! -d "$DATA" ]; then initdb -D "$DATA" -U postgres -A trust >/dev/null; fi
  pg_ctl -D "$DATA" -o "-k /tmp -p $PORT -c listen_addresses=''" -l /tmp/pg-build53-video-limit.log start >/dev/null
fi
PSQL=(psql -h /tmp -p "$PORT" -U postgres -v ON_ERROR_STOP=1)
"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" >/dev/null
"${PSQL[@]}" -d postgres -c "CREATE DATABASE $DB" >/dev/null
run_sql() { "${PSQL[@]}" -d "$DB" -f "$1"; }

"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
CREATE SCHEMA storage;
CREATE TABLE storage.buckets (
  id text PRIMARY KEY, public boolean NOT NULL, file_size_limit bigint,
  allowed_mime_types text[]
);
CREATE TABLE storage.objects (bucket_id text NOT NULL, name text NOT NULL, payload_marker text NOT NULL);
INSERT INTO storage.buckets VALUES
 ('private-media', false, 104857600, ARRAY['image/jpeg','image/png','image/heic','video/quicktime','video/mp4']);
INSERT INTO storage.objects VALUES ('private-media','fixture/existing.mov','PRESERVE_VIDEO_OBJECT');
SQL

echo '--- apply proposed 65 to disposable fixture ---'
run_sql "$ROOT/backend/migrations-proposed/65_private_video_size_limit.sql"
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id='private-media' AND public=false
                 AND file_size_limit=262144000
                 AND allowed_mime_types=ARRAY['image/jpeg','image/png','image/heic','video/quicktime','video/mp4']) THEN
    RAISE EXCEPTION 'migration 65 did not set the exact expected private-bucket limit/allowlist';
  END IF;
  IF (SELECT count(*) FROM storage.objects WHERE payload_marker='PRESERVE_VIDEO_OBJECT')<>1 THEN
    RAISE EXCEPTION 'migration 65 changed an existing object';
  END IF;
END $$;
SQL

echo '--- rollback config-only change ---'
run_sql "$ROOT/backend/migrations-proposed/65_private_video_size_limit.rollback.sql"
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id='private-media' AND public=false AND file_size_limit=104857600) THEN
    RAISE EXCEPTION 'rollback did not restore the baseline upload ceiling';
  END IF;
  IF (SELECT count(*) FROM storage.objects WHERE payload_marker='PRESERVE_VIDEO_OBJECT')<>1 THEN
    RAISE EXCEPTION 'rollback changed an existing object';
  END IF;
END $$;
UPDATE storage.buckets SET file_size_limit=200000000 WHERE id='private-media';
SQL

echo '--- fail-closed preflight for an unexpected baseline ---'
log=$(mktemp)
if run_sql "$ROOT/backend/migrations-proposed/65_private_video_size_limit.sql" >"$log" 2>&1; then
  rm -f "$log"
  echo 'FAIL: migration 65 accepted a non-baseline bucket configuration' >&2
  exit 1
fi
if ! grep -q 'differs from the audited 100 MiB baseline' "$log"; then
  cat "$log" >&2
  rm -f "$log"
  echo 'FAIL: unexpected baseline rejected for the wrong reason' >&2
  exit 1
fi
rm -f "$log"
echo "PASS: migration 65/rollback preserve existing object fixture and reject unknown config on local PostgreSQL 17 ($DB)"
