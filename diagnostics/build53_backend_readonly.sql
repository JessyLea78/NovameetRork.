-- Build 53 backend preflight — catalog/configuration only, no application rows.
-- Run ONLY after read-only access is granted to project konpsvqdyqrbmcfefabu.
-- This file intentionally does not query user content or execute DDL/DML.
BEGIN READ ONLY;

-- Project-local presence signals for the main objects under review.
SELECT object_name, to_regclass(object_name) AS resolved_object
FROM (VALUES
  ('public.posts'),
  ('public.post_media'),
  ('public.stories'),
  ('public.game_history'),
  ('public.game_matches'),
  ('public.game_rooms'),
  ('public.game_room_players'),
  ('public.lives'),
  ('storage.buckets'),
  ('storage.objects'),
  ('supabase_migrations.schema_migrations')
) AS expected(object_name)
ORDER BY object_name;

-- Exact row-security state for the tables relevant to publishing/history/LIVE.
SELECT n.nspname AS schema_name, c.relname AS table_name,
       c.relrowsecurity AS rls_enabled, c.relforcerowsecurity AS rls_forced
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE (n.nspname = 'public' AND c.relname = ANY(ARRAY[
         'posts','post_media','stories','game_history','game_matches','game_rooms','game_room_players','lives'
       ]))
   OR (n.nspname = 'storage' AND c.relname = 'objects')
ORDER BY n.nspname, c.relname;

-- Column catalog for the media/history rows (definitions only, no row data).
SELECT table_schema, table_name, ordinal_position, column_name, data_type,
       is_nullable, column_default
FROM information_schema.columns
WHERE (table_schema = 'public' AND table_name IN ('posts','post_media','stories','game_history'))
   OR (table_schema = 'storage' AND table_name = 'buckets')
ORDER BY table_schema, table_name, ordinal_position;

-- Exact policy expressions (review these before proposing any RLS changes).
SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_policies
WHERE (schemaname = 'public' AND tablename = ANY(ARRAY[
         'posts','post_media','stories','game_history','game_matches','game_rooms','game_room_players','lives'
       ]))
   OR (schemaname = 'storage' AND tablename = 'objects')
ORDER BY schemaname, tablename, policyname;

-- Table-level grants, including authenticated/service_role only.
SELECT table_schema, table_name, grantee, privilege_type
FROM information_schema.role_table_grants
WHERE (table_schema = 'public' AND table_name IN ('posts','post_media','stories','game_history'))
   OR (table_schema = 'storage' AND table_name IN ('buckets','objects'))
ORDER BY table_schema, table_name, grantee, privilege_type;

-- Storage bucket privacy, size limit and MIME allowlist (configuration only).
SELECT id, public, file_size_limit, allowed_mime_types
FROM storage.buckets
WHERE id IN ('media','private-media')
ORDER BY id;

-- Relevant function signatures, ACLs, security-definer flags and definitions.
SELECT n.nspname AS schema_name, p.proname AS function_name,
       pg_get_function_identity_arguments(p.oid) AS identity_arguments,
       p.prosecdef AS security_definer, p.proconfig AS function_settings,
       p.proacl AS acl, pg_get_functiondef(p.oid) AS definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = ANY(ARRAY[
    'record_solo_game_history','archive_game_match_history','archive_game_room_history',
    'acting_uid','create_post','start_live','finish_live'
  ])
ORDER BY p.proname, pg_get_function_identity_arguments(p.oid);

-- Trigger names, enabled state and exact function binding for archive paths.
SELECT n.nspname AS schema_name, c.relname AS table_name, t.tgname AS trigger_name,
       t.tgenabled AS enabled_state, pg_get_triggerdef(t.oid, true) AS definition
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT t.tgisinternal
  AND ((n.nspname = 'public' AND c.relname IN ('game_matches','game_rooms'))
       OR (n.nspname = 'storage' AND c.relname = 'objects'))
ORDER BY n.nspname, c.relname, t.tgname;

ROLLBACK;
