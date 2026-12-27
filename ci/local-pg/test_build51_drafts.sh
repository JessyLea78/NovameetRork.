#!/usr/bin/env bash
# Replays versioned Build 52 migration proposals and SQL regressions on an isolated LOCAL PostgreSQL 17 database.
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
# A pre-existing media/tag row must survive migrations/rollbacks byte-for-byte.
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
INSERT INTO public.posts(id,user_id,kind,caption,visibility,media_url,photo_tags)
VALUES ('54000000-0000-4000-8000-000000000001','51000000-0000-4000-8000-000000000011',
        'photo',NULL,'public','https://fixture.invalid/legacy-photo.jpg',
        ARRAY['{"profile_id":"51000000-0000-4000-8000-000000000012","x":0.3,"y":0.7}'::text, 'legacy-opaque-photo-tag']);
SQL
echo '--- audited baseline: message deletion migration 43 ---'
run_sql "$ROOT/backend/migrations-audit/43_message_deletions.sql"
# The owner-provided read-only audit says the official schema at migration 55 is missing
# this function despite migration 43; reproduce that drift only in this disposable local DB.
"${PSQL[@]}" -d "$DB" <<'SQL'
DO $$ BEGIN
  IF to_regprocedure('public.retract_message(uuid)') IS NULL THEN
    RAISE EXCEPTION 'fixture drift: audited migration 43 did not create retract_message';
  END IF;
END $$;
DROP FUNCTION public.retract_message(uuid);
SQL
versions=(56_selected_mentions 57_story_conversation_replies 58_post_voice_comments 59_story_comments 60_story_photo_duration 61_game_history 62_message_retraction_cleanup)
for version in "${versions[@]}"; do
  echo "--- apply proposed migration: $version ---"
  run_sql "$ROOT/backend/migrations-proposed/${version}.sql"
done

# Assert existing iOS grants, additive ID grants, and exact historical text[] preservation before rollback.
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DO $$ BEGIN
  UPDATE public.posts SET caption='preservation probe' WHERE id='54000000-0000-4000-8000-000000000001';
  IF NOT has_column_privilege('authenticated','public.posts','photo_tags','INSERT')
     OR NOT has_column_privilege('authenticated','public.posts','photo_tags','UPDATE')
     OR NOT has_column_privilege('authenticated','public.posts','tagged_profile_ids','INSERT')
     OR NOT has_column_privilege('authenticated','public.posts','tagged_profile_ids','UPDATE') THEN
    RAISE EXCEPTION 'iOS authenticated insert/update column grants do not match the text[] and selected-id contract';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.posts WHERE id='54000000-0000-4000-8000-000000000001'
                 AND media_url='https://fixture.invalid/legacy-photo.jpg'
                 AND photo_tags=ARRAY['{"profile_id":"51000000-0000-4000-8000-000000000012","x":0.3,"y":0.7}'::text, 'legacy-opaque-photo-tag']
                 AND tagged_profile_ids='{}'::uuid[]) THEN
    RAISE EXCEPTION 'legacy photo URL/tags changed or were not preserved';
  END IF;
END $$;
SQL

# Every Build 51 SECURITY DEFINER entry point is constrained to an empty search_path.
"${PSQL[@]}" -d "$DB" <<'SQL'
DO $verify_secdef$
DECLARE unsafe text[]; total integer;
BEGIN
  SELECT count(*) INTO total FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname = ANY(ARRAY[
    'guard_post_photo_tags','posts_mentions_trg','fill_story_reply_owner',
    'can_read_linked_story_dm_context','guard_message_story_context',
    'can_read_post_comment_audio','can_delete_post_comment_audio',
    'can_view_story_discussion','can_read_story_comment_audio','notify_story_comment',
    'record_solo_game_history','capture_classic_game_move','archive_game_match_history',
    'archive_game_room_history','retract_message']);
  SELECT array_agg(p.proname ORDER BY p.proname) INTO unsafe
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname = ANY(ARRAY[
    'guard_post_photo_tags','posts_mentions_trg','fill_story_reply_owner',
    'can_read_linked_story_dm_context','guard_message_story_context',
    'can_read_post_comment_audio','can_delete_post_comment_audio',
    'can_view_story_discussion','can_read_story_comment_audio','notify_story_comment',
    'record_solo_game_history','capture_classic_game_move','archive_game_match_history',
    'archive_game_room_history','retract_message'])
     AND (NOT p.prosecdef OR NOT coalesce(p.proconfig,ARRAY[]::text[]) @> ARRAY['search_path=""']);
  IF total<>15 OR unsafe IS NOT NULL THEN
    RAISE EXCEPTION 'unsafe or missing Build 51 SECURITY DEFINER routine(s): count %, routines %',total,unsafe;
  END IF;
END;
$verify_secdef$;
SQL

# Verify that applying an already-installed unnumbered draft fails in its explicit preflight.
expect_preflight_reject() {
  local version="$1" pattern="$2" log
  log=$(mktemp)
  if run_sql "$ROOT/backend/migrations-proposed/${version}.sql" >"$log" 2>&1; then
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
expect_preflight_reject 56_selected_mentions 'tagged_profile_ids already exists'
expect_preflight_reject 57_story_conversation_replies 'already exists|already has'
expect_preflight_reject 58_post_voice_comments 'columns already exist'
expect_preflight_reject 59_story_comments 'table already exists'
expect_preflight_reject 60_story_photo_duration 'photo_display_seconds already exists'
expect_preflight_reject 61_game_history 'table already exists'
expect_preflight_reject 62_message_retraction_cleanup 'already exists'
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
  local version="$1" pattern="$2" log
  log=$(mktemp)
  if run_sql "$ROOT/backend/migrations-proposed/${version}.rollback.sql" >"$log" 2>&1; then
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
expect_rollback_reject 59_story_comments 'Story comments exist'
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DELETE FROM public.notifications WHERE story_id IN
 (SELECT id FROM public.stories WHERE media_url='https://example.test/rollback-story.jpg');
DELETE FROM public.story_comments WHERE body='rollback guard probe';
DELETE FROM public.stories WHERE media_url='https://example.test/rollback-story.jpg';
INSERT INTO public.stories(user_id,kind,visibility,media_url,duration_seconds,photo_display_seconds)
 VALUES('51000000-0000-4000-8000-000000000001','photo','public','https://example.test/manual-duration.jpg',NULL,0);
SQL
expect_rollback_reject 60_story_photo_duration 'photo_display_seconds'
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DELETE FROM public.stories WHERE media_url='https://example.test/manual-duration.jpg';
DELETE FROM auth.users WHERE id IN ('51000000-0000-4000-8000-000000000001','51000000-0000-4000-8000-000000000002');
SQL
echo 'PASS: Story-comment and manual-duration rollbacks refuse to discard retained rows'

for version in 62_message_retraction_cleanup 61_game_history 60_story_photo_duration 59_story_comments 58_post_voice_comments 57_story_conversation_replies 56_selected_mentions; do
  echo "--- rollback smoke test: $version ---"
  name=${version#*_}
  if [ "$name" = game_history ]; then
    "${PSQL[@]}" -d "$DB" -c "INSERT INTO public.game_history(source_kind,source_id,game,started_at,participants) VALUES ('solo',gen_random_uuid(),'rollback_probe',now(),ARRAY[gen_random_uuid()])" >/dev/null
    guard_log=$(mktemp)
    if "${PSQL[@]}" -d "$DB" -f "$ROOT/backend/migrations-proposed/${version}.rollback.sql" >"$guard_log" 2>&1; then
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
  run_sql "$ROOT/backend/migrations-proposed/${version}.rollback.sql"
done
"${PSQL[@]}" -d "$DB" <<'SQL' >/dev/null
DO $$ BEGIN
  UPDATE public.posts SET caption='preservation probe after rollback' WHERE id='54000000-0000-4000-8000-000000000001';
  IF NOT has_column_privilege('authenticated','public.posts','photo_tags','INSERT')
     OR NOT has_column_privilege('authenticated','public.posts','photo_tags','UPDATE') THEN
    RAISE EXCEPTION 'rollback changed the pre-existing photo_tags grants';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.posts WHERE id='54000000-0000-4000-8000-000000000001'
                 AND media_url='https://fixture.invalid/legacy-photo.jpg'
                 AND photo_tags=ARRAY['{"profile_id":"51000000-0000-4000-8000-000000000012","x":0.3,"y":0.7}'::text, 'legacy-opaque-photo-tag']) THEN
    RAISE EXCEPTION 'legacy media row was not preserved through guarded rollback suite';
  END IF;
END $$;
SQL
echo "PASS: seven versioned Build 52 proposals applied; SQL/RLS tests and rollbacks passed; legacy media row preserved in PostgreSQL 17 database $DB"
