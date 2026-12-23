#!/usr/bin/env bash
# Replays Build 51 drafts and transactional regression tests on an isolated LOCAL PostgreSQL database.
# This script never contains or uses a Supabase URL/key and must not be pointed at a remote DB.
set -euo pipefail
export PATH=/usr/lib/postgresql/17/bin:$PATH
DATA=${PGDATA_LOCAL:-/tmp/pgdata}
PORT=${PGPORT_LOCAL:-5544}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
DB=${BUILD51_TEST_DB:-novameet_build51_local}
if ! pg_isready -h /tmp -p "$PORT" >/dev/null 2>&1; then
  if [ ! -d "$DATA" ]; then initdb -D "$DATA" -U postgres -A trust >/dev/null; fi
  pg_ctl -D "$DATA" -o "-k /tmp -p $PORT -c listen_addresses=''" -l /tmp/pg-build51.log start >/dev/null
fi
PSQL=(psql -h /tmp -p "$PORT" -U postgres -v ON_ERROR_STOP=1)
"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" >/dev/null
"${PSQL[@]}" -d postgres -c "CREATE DATABASE $DB" >/dev/null
run_sql() { "${PSQL[@]}" -d "$DB" -f "$1"; }
echo '--- isolated fixture ---'
run_sql "$HERE/build51_fixture.sql"
echo '--- audited baseline: message deletion migration 43 ---'
run_sql "$ROOT/backend/migrations-audit/43_message_deletions.sql"
for name in selected_mentions story_conversation_replies post_voice_comments story_comments story_photo_duration game_history message_retraction_cleanup; do
  echo "--- apply Build 51 draft: $name ---"
  run_sql "$ROOT/backend/migrations-drafts/build51_${name}.sql"
done

# Verify that applying an already-installed unnumbered draft fails in its explicit preflight.
expect_preflight_reject() {
  local name="$1" pattern="$2" log
  log=$(mktemp)
  if run_sql "$ROOT/backend/migrations-drafts/build51_${name}.sql" >"$log" 2>&1; then
    rm -f "$log"
    echo "FAIL: duplicate apply unexpectedly succeeded for $name" >&2
    exit 1
  fi
  if ! grep -Eqi "$pattern" "$log"; then
    cat "$log" >&2
    rm -f "$log"
    echo "FAIL: $name failed outside its expected preflight" >&2
    exit 1
  fi
  rm -f "$log"
}
expect_preflight_reject selected_mentions 'column already exists'
expect_preflight_reject story_conversation_replies 'already exists|already has'
expect_preflight_reject post_voice_comments 'columns already exist'
expect_preflight_reject story_comments 'table already exists'
expect_preflight_reject story_photo_duration 'already appears installed'
expect_preflight_reject game_history 'table already exists'
expect_preflight_reject message_retraction_cleanup 'already appears installed'
echo 'PASS: all seven drafts fail closed on a duplicate local apply via their preflight'
for name in selected_mentions story_conversation_replies post_voice_comments story_comments story_photo_duration game_history message_retraction_cleanup; do
  echo "--- regression test: $name ---"
  run_sql "$ROOT/backend/tests/build51_${name}.sql"
done
# Exercise data-preserving rollback guards with synthetic rows on this disposable fixture.
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
 ('51000000-0000-4000-8000-000000000001','authenticated','authenticated','b51-rollback-owner@test.invalid',now()),
 ('51000000-0000-4000-8000-000000000002','authenticated','authenticated','b51-rollback-author@test.invalid',now());
INSERT INTO public.stories(user_id,kind,visibility,media_url)
 VALUES('51000000-0000-4000-8000-000000000001','photo','public','https://example.test/rollback-story.jpg');
INSERT INTO public.story_comments(story_id,user_id,body)
 SELECT id,'51000000-0000-4000-8000-000000000002','rollback guard probe'
   FROM public.stories WHERE media_url='https://example.test/rollback-story.jpg';
SQL
expect_rollback_reject() {
  local name="$1" pattern="$2" log
  log=$(mktemp)
  if run_sql "$ROOT/backend/migrations-drafts/build51_${name}.rollback.sql" >"$log" 2>&1; then
    rm -f "$log"
    echo "FAIL: $name rollback unexpectedly accepted retained test data" >&2
    exit 1
  fi
  if ! grep -Eqi "$pattern" "$log"; then
    cat "$log" >&2
    rm -f "$log"
    echo "FAIL: $name rollback failed outside its data guard" >&2
    exit 1
  fi
  rm -f "$log"
}
expect_rollback_reject story_comments 'Story comments exist'
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DELETE FROM public.notifications WHERE story_id IN
 (SELECT id FROM public.stories WHERE media_url='https://example.test/rollback-story.jpg');
DELETE FROM public.story_comments WHERE body='rollback guard probe';
DELETE FROM public.stories WHERE media_url='https://example.test/rollback-story.jpg';
INSERT INTO public.stories(user_id,kind,visibility,media_url,duration_seconds)
 VALUES('51000000-0000-4000-8000-000000000001','photo','public','https://example.test/manual-duration.jpg',0);
SQL
expect_rollback_reject story_photo_duration 'manual duration 0'
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DELETE FROM public.stories WHERE media_url='https://example.test/manual-duration.jpg';
DELETE FROM auth.users WHERE id IN ('51000000-0000-4000-8000-000000000001','51000000-0000-4000-8000-000000000002');
SQL
echo 'PASS: Story-comment and manual-duration rollbacks refuse to discard retained rows'

for name in message_retraction_cleanup game_history story_photo_duration story_comments post_voice_comments story_conversation_replies selected_mentions; do
  echo "--- rollback smoke test: $name ---"
  if [ "$name" = game_history ]; then
    "${PSQL[@]}" -d "$DB" -c "INSERT INTO public.game_history(source_kind,source_id,game,started_at,participants) VALUES ('solo',gen_random_uuid(),'rollback_probe',now(),ARRAY[gen_random_uuid()])" >/dev/null
    guard_log=$(mktemp)
    if "${PSQL[@]}" -d "$DB" -f "$ROOT/backend/migrations-drafts/build51_${name}.rollback.sql" >"$guard_log" 2>&1; then
      rm -f "$guard_log"
      echo 'FAIL: game history rollback unexpectedly accepted non-empty archive' >&2
      exit 1
    fi
    if ! grep -q 'contains archived rows' "$guard_log"; then
      cat "$guard_log" >&2
      rm -f "$guard_log"
      echo 'FAIL: game history rollback failed for an unexpected reason' >&2
      exit 1
    fi
    rm -f "$guard_log"
    "${PSQL[@]}" -d "$DB" -c "DELETE FROM public.game_history WHERE game='rollback_probe'" >/dev/null
  fi
  run_sql "$ROOT/backend/migrations-drafts/build51_${name}.rollback.sql"
done
echo "PASS: Build 51 drafts applied, SQL regressions passed, and all rollback smoke tests passed on local PostgreSQL database $DB"
