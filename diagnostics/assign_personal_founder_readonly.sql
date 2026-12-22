-- READ ONLY diagnostic query for Supabase SQL Editor.
-- Run this as ONE statement in the intended project. It performs SELECTs only:
-- no DDL, DML, settings changes, temp objects, or migration operations.
-- It reports every overload named assign_personal_founder, helper routines found
-- from catalog dependencies and routine-body call references, triggers on
-- public.app_roles/public.profiles, unique constraints/indexes on the affected
-- tables (including notifications/invitations), and RLS state/policies.
-- Dynamic SQL calls cannot always be resolved statically; see the final row.

WITH RECURSIVE
wanted_tables(schema_name, table_name) AS (
  VALUES ('public','app_roles'), ('public','profiles'),
         ('public','notifications'), ('public','founder_invitations')
),
tables AS (
  SELECT wt.schema_name, wt.table_name,
         c.oid AS table_oid,
         coalesce(c.relrowsecurity, false) AS rls_enabled,
         coalesce(c.relforcerowsecurity, false) AS rls_forced
  FROM wanted_tables wt
  LEFT JOIN pg_namespace n ON n.nspname = wt.schema_name
  LEFT JOIN pg_class c ON c.relnamespace = n.oid AND c.relname = wt.table_name
),
rpc AS (
  SELECT p.oid, n.nspname, p.proname,
         pg_get_function_identity_arguments(p.oid) AS identity_arguments,
         pg_get_function_result(p.oid) AS result_type,
         pg_get_functiondef(p.oid) AS definition,
         p.prosecdef AS security_definer,
         p.provolatile AS volatility,
         p.proconfig AS function_settings,
         p.proacl AS function_acl
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'assign_personal_founder'
    AND p.prokind IN ('f','p')
),
triggers AS (
  SELECT t.oid AS trigger_oid,
         ns.nspname AS table_schema,
         c.relname AS table_name,
         t.tgname AS trigger_name,
         t.tgenabled AS enabled_state,
         t.tgisinternal AS is_internal,
         pg_get_triggerdef(t.oid, true) AS trigger_definition,
         p.oid AS trigger_function_oid,
         pn.nspname AS function_schema,
         p.proname AS function_name,
         pg_get_function_identity_arguments(p.oid) AS function_arguments,
         pg_get_functiondef(p.oid) AS function_definition
  FROM pg_trigger t
  JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace ns ON ns.oid = c.relnamespace
  JOIN pg_proc p ON p.oid = t.tgfoid
  JOIN pg_namespace pn ON pn.oid = p.pronamespace
  WHERE ns.nspname = 'public' AND c.relname IN ('app_roles','profiles')
),
routine_roots AS (
  SELECT 'rpc'::text AS root_kind, oid AS root_oid FROM rpc
  UNION
  SELECT 'table_trigger'::text, trigger_function_oid FROM triggers WHERE NOT is_internal
),
routine_walk(oid, root_kind, root_oid, depth, path) AS (
  SELECT root_oid, root_kind, root_oid, 0, ARRAY[root_oid]::oid[]
  FROM routine_roots
  UNION ALL
  SELECT next_routine.oid, w.root_kind, w.root_oid,
         w.depth + 1, w.path || next_routine.oid
  FROM routine_walk w
  CROSS JOIN LATERAL (
    -- PostgreSQL records dependencies for some SQL routines, but not every
    -- PL/pgSQL body reference, so also scan routine text for user-defined calls.
    SELECT referenced.oid
    FROM pg_depend d
    JOIN pg_proc referenced ON referenced.oid = d.refobjid
    WHERE d.classid = 'pg_proc'::regclass
      AND d.objid = w.oid
      AND d.refclassid = 'pg_proc'::regclass
      AND referenced.prokind IN ('f','p')
    UNION
    SELECT called.oid
    FROM regexp_matches(
           pg_get_functiondef(w.oid),
           '(?:(public|auth|extensions)\s*\.\s*)?([A-Za-z_][A-Za-z_0-9]*)\s*\(',
           'gi'
         ) AS token(captures)
    JOIN pg_proc called ON called.proname = token.captures[2]
    JOIN pg_namespace called_ns ON called_ns.oid = called.pronamespace
    WHERE called.prokind IN ('f','p')
      AND called_ns.nspname = coalesce(nullif(token.captures[1], ''), 'public')
  ) AS next_routine
  WHERE w.depth < 8
    AND NOT next_routine.oid = ANY(w.path)
),
routine_details AS (
  SELECT p.oid,
         n.nspname AS function_schema,
         p.proname AS function_name,
         pg_get_function_identity_arguments(p.oid) AS identity_arguments,
         pg_get_function_result(p.oid) AS result_type,
         pg_get_functiondef(p.oid) AS definition,
         p.prosecdef AS security_definer,
         p.provolatile AS volatility,
         p.proconfig AS function_settings,
         p.proacl AS function_acl,
         min(w.depth) AS minimum_depth,
         array_agg(DISTINCT w.root_kind || ':' ||
           CASE WHEN w.root_kind = 'rpc' THEN 'assign_personal_founder'
                ELSE 'trigger_on_' || coalesce((SELECT tr.table_name FROM triggers tr WHERE tr.trigger_function_oid = w.root_oid LIMIT 1), 'app_roles_or_profiles')
           END) AS discovered_from
  FROM routine_walk w
  JOIN pg_proc p ON p.oid = w.oid
  JOIN pg_namespace n ON n.oid = p.pronamespace
  GROUP BY p.oid, n.nspname, p.proname, p.prosecdef, p.provolatile, p.proconfig, p.proacl
),
unique_objects AS (
  SELECT tb.schema_name, tb.table_name,
         con.conname AS object_name,
         CASE con.contype WHEN 'p' THEN 'PRIMARY KEY' WHEN 'u' THEN 'UNIQUE CONSTRAINT' END AS object_type,
         pg_get_constraintdef(con.oid, true) AS definition,
         i.indexrelid,
         CASE WHEN i.indexrelid IS NOT NULL THEN pg_get_indexdef(i.indexrelid) END AS index_definition
  FROM tables tb
  JOIN pg_constraint con ON con.conrelid = tb.table_oid AND con.contype IN ('p','u')
  LEFT JOIN pg_index i ON i.indexrelid = con.conindid
  UNION ALL
  SELECT tb.schema_name, tb.table_name,
         ci.relname AS object_name,
         'UNIQUE INDEX'::text AS object_type,
         NULL::text AS definition,
         i.indexrelid,
         pg_get_indexdef(i.indexrelid) AS index_definition
  FROM tables tb
  JOIN pg_index i ON i.indrelid = tb.table_oid AND i.indisunique
  JOIN pg_class ci ON ci.oid = i.indexrelid
  WHERE NOT EXISTS (SELECT 1 FROM pg_constraint con WHERE con.conindid = i.indexrelid AND con.contype IN ('p','u'))
),
rls_details AS (
  SELECT tb.schema_name, tb.table_name, tb.table_oid,
         tb.rls_enabled, tb.rls_forced,
         coalesce((
           SELECT jsonb_agg(jsonb_build_object(
             'policy_name', pol.policyname,
             'permissive', pol.permissive,
             'roles', pol.roles,
             'command', pol.cmd,
             'using', pol.qual,
             'with_check', pol.with_check
           ) ORDER BY pol.policyname)
           FROM pg_policies pol
           WHERE pol.schemaname = tb.schema_name AND pol.tablename = tb.table_name
         ), '[]'::jsonb) AS policies
  FROM tables tb
)
SELECT section, object_key, details
FROM (
  -- 1) The exact function body deployed in this project, including overloads.
  SELECT 'rpc_definition'::text AS section,
         coalesce(r.nspname || '.' || r.proname || '(' || r.identity_arguments || ')', 'assign_personal_founder: NOT FOUND') AS object_key,
         CASE WHEN r.oid IS NULL THEN jsonb_build_object('present', false)
              ELSE jsonb_build_object(
                'present', true,
                'schema', r.nspname,
                'identity_arguments', r.identity_arguments,
                'returns', r.result_type,
                'security_definer', r.security_definer,
                'volatility', r.volatility,
                'settings', r.function_settings,
                'acl', r.function_acl,
                'definition', r.definition
              ) END AS details
  FROM (SELECT * FROM rpc UNION ALL SELECT NULL::oid, NULL::name, NULL::name, NULL::text, NULL::text, NULL::text, NULL::boolean, NULL::"char", NULL::text[], NULL::aclitem[] WHERE NOT EXISTS (SELECT 1 FROM rpc)) r

  UNION ALL
  -- 2) RPC/helper/trigger routine definitions discovered via catalogs and body scan.
  SELECT 'routine_dependency',
         rd.function_schema || '.' || rd.function_name || '(' || rd.identity_arguments || ')',
         jsonb_build_object(
           'minimum_depth_from_root', rd.minimum_depth,
           'discovered_from', rd.discovered_from,
           'returns', rd.result_type,
           'security_definer', rd.security_definer,
           'volatility', rd.volatility,
           'settings', rd.function_settings,
           'acl', rd.function_acl,
           'definition', rd.definition
         )
  FROM routine_details rd

  UNION ALL
  -- 3) Every trigger attached to app_roles or profiles, plus its function body.
  SELECT 'trigger',
         tr.table_schema || '.' || tr.table_name || '.' || tr.trigger_name,
         jsonb_build_object(
           'enabled_state', tr.enabled_state,
           'trigger_definition', tr.trigger_definition,
           'function', tr.function_schema || '.' || tr.function_name || '(' || tr.function_arguments || ')',
           'function_definition', tr.function_definition
         )
  FROM triggers tr

  UNION ALL
  -- 4) PRIMARY KEY/UNIQUE constraints and unique indexes on relevant tables.
  SELECT 'unique_constraint_or_index',
         u.schema_name || '.' || u.table_name || '.' || u.object_name,
         jsonb_build_object(
           'type', u.object_type,
           'constraint_definition', u.definition,
           'index_definition', u.index_definition
         )
  FROM unique_objects u

  UNION ALL
  -- 5) RLS flags and policies on affected tables, including notification/invitation side-effect tables.
  SELECT 'rls',
         rd.schema_name || '.' || rd.table_name,
         jsonb_build_object(
           'table_exists', rd.table_oid IS NOT NULL,
           'row_level_security_enabled', rd.rls_enabled,
           'force_row_level_security', rd.rls_forced,
           'policies', rd.policies
         )
  FROM rls_details rd

  UNION ALL
  SELECT 'coverage_note', 'static_call_scan',
         jsonb_build_object(
           'note', 'Routine dependencies are gathered from pg_depend and function-call names in routine definitions (recursive, up to 8 levels). PostgreSQL does not record every PL/pgSQL reference; dynamically constructed SQL cannot be resolved statically. Review each returned function body for EXECUTE/dynamic SQL and any additional called routines.'
         )
) report
ORDER BY section, object_key;
