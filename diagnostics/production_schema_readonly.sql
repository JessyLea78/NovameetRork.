-- Read-only preflight for migrations 53/54. This file is for an authorized
-- connection to the existing Supabase project AFTER it is active. It does not
-- read user rows or modify schema/data. Run with psql -X -v ON_ERROR_STOP=1.
BEGIN TRANSACTION READ ONLY;

-- 1) Database/runtime and migration-history table existence (no project data).
SELECT current_database() AS database_name,
       current_setting('server_version') AS postgres_version,
       to_regclass('supabase_migrations.schema_migrations') AS migration_history_table;

-- If migration_history_table above is non-NULL, inspect versions 50–54 with:
-- SELECT version, name FROM supabase_migrations.schema_migrations
-- WHERE version::text ~ '^(50|51|52|53|54)$' OR name ~ '(^|_)(50|51|52|53|54)(_|$)'
-- ORDER BY version;

-- 2) Presence of required objects without reading any account/profile data.
WITH expected(object_name) AS (VALUES
  ('public.app_roles'), ('public.profiles'), ('public.referrals'),
  ('public.founder_invitations'), ('public.notifications'),
  ('public.assign_personal_founder(uuid)'), ('public.owner_search_users(text,integer)'),
  ('public.assert_owner()'), ('public.start_referral_intent(text)'),
  ('public.claim_referral_intent(uuid)'), ('public.referral_stats()'),
  ('public.founder_referral_board()'), ('public.owner_referral_overview()'),
  ('public.register_referral(uuid)'), ('public.register_referral_by_username(text)'),
  ('auth.users'), ('auth.identities')
)
SELECT object_name,
       CASE WHEN object_name LIKE '%(%' THEN to_regprocedure(object_name) IS NOT NULL
            ELSE to_regclass(object_name) IS NOT NULL END AS exists
FROM expected ORDER BY object_name;

-- 3) Relevant table columns only (names/types/nullability; no rows).
SELECT table_schema, table_name, column_name, data_type, is_nullable
FROM information_schema.columns
WHERE (table_schema, table_name) IN (
  ('public','app_roles'), ('public','profiles'), ('public','referrals'),
  ('public','referral_intents'), ('public','founder_invitations'),
  ('auth','users'), ('auth','identities')
)
ORDER BY table_schema, table_name, ordinal_position;

-- 4) RLS flags and policies for relevant tables.
SELECT n.nspname AS schema_name, c.relname AS table_name,
       c.relrowsecurity AS rls_enabled, c.relforcerowsecurity AS rls_forced
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE (n.nspname, c.relname) IN (
  ('public','app_roles'), ('public','profiles'), ('public','referrals'),
  ('public','referral_intents'), ('public','founder_invitations')
)
ORDER BY 1,2;

SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_policies
WHERE schemaname IN ('public','auth')
  AND tablename IN ('app_roles','profiles','referrals','referral_intents','founder_invitations','users','identities')
ORDER BY schemaname, tablename, policyname;

-- 5) Unique constraints/indexes required for founder numbering and one referral/account.
SELECT n.nspname AS schema_name, t.relname AS table_name, i.relname AS index_name,
       ix.indisunique AS is_unique, pg_get_indexdef(i.oid) AS definition
FROM pg_index ix
JOIN pg_class t ON t.oid = ix.indrelid
JOIN pg_class i ON i.oid = ix.indexrelid
JOIN pg_namespace n ON n.oid = t.relnamespace
WHERE (n.nspname,t.relname) IN (('public','app_roles'),('public','referrals'))
  AND (ix.indisunique OR i.relname ILIKE '%referrer%')
ORDER BY 1,2,3;

-- 6) Effective function definitions/security metadata (source text omitted).
SELECT n.nspname AS schema_name, p.proname AS function_name,
       pg_get_function_identity_arguments(p.oid) AS arguments,
       pg_get_function_result(p.oid) AS result_type,
       p.prosecdef AS security_definer, p.provolatile AS volatility,
       p.proconfig AS function_settings, p.proacl AS acl
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname IN (
  'assign_personal_founder','owner_search_users','assert_owner',
  'start_referral_intent','claim_referral_intent','referral_stats',
  'founder_referral_board','owner_referral_overview',
  'register_referral','register_referral_by_username',
  'attribute_referral_on_auth_user_insert','referral_signup_confirmed'
)
ORDER BY p.proname, arguments;

-- 7) Trigger inventory, limited to the two affected tables.
SELECT n.nspname AS schema_name, c.relname AS table_name, t.tgname AS trigger_name,
       t.tgenabled AS enabled, pg_get_triggerdef(t.oid, true) AS definition
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT t.tgisinternal
  AND ((n.nspname = 'auth' AND c.relname = 'users')
       OR (n.nspname = 'public' AND c.relname = 'app_roles'))
ORDER BY n.nspname, c.relname, t.tgname;

-- 8) Client grants for relevant tables (RLS is additional, not a substitute for grants).
SELECT table_schema, table_name, grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND table_name IN ('app_roles','profiles','referrals','referral_intents','founder_invitations')
  AND grantee IN ('PUBLIC','anon','authenticated')
ORDER BY table_name, grantee, privilege_type;

ROLLBACK;
