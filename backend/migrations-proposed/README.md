# Build 52 versioned migration proposals — NOT APPLIED

These files are a proposed sequence based on the repository's audited local migration set
through `55_founder_invitation_delivery.sql`. They have **not** been applied to Supabase.
The user reports an independent Primary audit through migration 55 for project `konpsvqdyqrbmcfefabu`; the current Supabase connector in this session still exposes only inactive `xhievcvwjbioevrgfnqk`, so no authenticated live schema query has been performed here.
Never point the tests or a migration runner at another Supabase project.

Sequence:

1. `56_selected_mentions.sql` — adds only `posts.tagged_profile_ids`; requires the existing
   `posts.photo_tags text[] NOT NULL DEFAULT '{}'::text[]` column and its existing authenticated
   INSERT/UPDATE grants. New position tags are JSON-encoded text[] entries; unknown legacy entries
   remain opaque. It does not create, convert, rewrite, or drop `photo_tags` or media rows.
2. `57_story_conversation_replies.sql` — additive Story-to-DM linkage, legacy reply owner backfill,
   and owner-scoped drafts/RLS.
3. `58_post_voice_comments.sql` — additive voice-comment fields and owner-safe access rules.
4. `59_story_comments.sql` — additive Story discussion table, RLS, and notifications.
5. `60_story_photo_duration.sql` — additive nullable photo-only display duration; existing video
   duration and Story rows remain unchanged.
6. `61_game_history.sql` — additive `game_history`, participant RLS, solo RPC, and match/room archive
   triggers. Rollback refuses to drop non-empty history.
7. `62_message_retraction_cleanup.sql` — additive cleanup helper for retracted-message media.
8. `63_live_seven_broadcasters.sql` — replaces only the reviewed LIVE RPCs from 37/44 to allow a
   seven-broadcaster stage (host + six cohosts); ordinary viewers still follow `lives.max_viewers`.
   It changes no existing LIVE/comment/invitation rows or media. Its preflight refuses unexpected
   LIVE function definitions; the rollback restores the reviewed three-cohost RPCs without deleting data.

## Local verification

`bash ci/local-pg/test_build52_migrations.sh` starts a disposable PostgreSQL 17 cluster, builds the
repository fixture, applies proposals 56–62 in order, runs their SQL/RLS regressions, confirms
repeat-apply preflights fail closed, and runs guarded rollback checks. The suite does not contact
Supabase or App Store Connect. Migration 63 is a separate additive replacement of the reviewed
LIVE RPCs; it requires the actual migration-37/44 baseline and is not exercised by that generic
fixture. Source-level checks cover its seven-broadcaster caps and guarded rollback, but this is not
runtime proof against the Primary project. No local fixture proves that its migration ledger or
LIVE object definitions match production.

Before any production use, compare the exact Primary migration ledger and object definitions,
inspect grants/RLS/storage policies and existing data, review each SQL/rollback pair, then request
explicit authorization for the specific reviewed migration set. No production migration is
approved by this README.
