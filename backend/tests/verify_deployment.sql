-- Read-only check that the audit migrations are live on the project.
select json_build_object(
  'anon_table_privileges', (select count(*) from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'),
  'authenticated_select_tables', (select count(distinct table_name) from information_schema.role_table_grants where grantee = 'authenticated' and table_schema = 'public' and privilege_type = 'SELECT'),
  'rls_disabled_tables', (select coalesce(json_agg(relname), '[]') from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity),
  'security_functions', (select json_agg(proname order by proname) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('is_blocked_between','are_friends','can_view_content','try_uuid','record_post_view','get_or_create_direct_conversation','is_conversation_member','username_available')),
  'anon_can_execute', (select coalesce(json_agg(proname), '[]') from pg_proc where pronamespace = 'public'::regnamespace and has_function_privilege('anon', oid, 'execute') and prokind = 'f' and proname not like 'pg\_%'),
  'buckets', (select json_agg(json_build_object('id', id, 'public', public, 'limit', file_size_limit, 'types', allowed_mime_types)) from storage.buckets),
  'storage_policies', (select json_agg(policyname order by policyname) from pg_policies where schemaname = 'storage'),
  'public_policies', (select count(*) from pg_policies where schemaname = 'public'),
  'media_bucket_columns', (select json_agg(table_name || '.' || column_name) from information_schema.columns where table_schema = 'public' and column_name = 'media_bucket'),
  'realtime_tables', (select json_agg(tablename order by tablename) from pg_publication_tables where pubname = 'supabase_realtime'),
  'profiles_update_columns', (select json_agg(column_name order by column_name) from information_schema.column_privileges where grantee = 'authenticated' and table_schema = 'public' and table_name = 'profiles' and privilege_type = 'UPDATE'),
  'users', (select count(*) from auth.users),
  'posts', (select count(*) from public.posts),
  'objects', (select count(*) from storage.objects)
) as deployment;
