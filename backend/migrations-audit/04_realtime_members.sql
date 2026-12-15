-- Additive: lets ChatView receive read receipts (conversation_members UPDATE) in realtime.
-- RLS still applies: only members of the conversation receive the rows.
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='conversation_members') then
    alter publication supabase_realtime add table public.conversation_members;
  end if;
end $$;
select tablename from pg_publication_tables where pubname='supabase_realtime' order by 1;
