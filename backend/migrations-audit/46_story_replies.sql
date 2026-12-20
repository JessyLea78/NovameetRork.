-- 46 : réponses aux stories (lot 5). Purement additif et réversible.
-- Une réponse est un message texte court adressé à l'auteur d'une story active.
-- Aucune table existante n'est modifiée, aucune donnée supprimée, aucun envoi de notification
-- (la contrainte notifications_kind_check ne connaît pas encore ce type : on ne la contourne pas).
begin;

create table if not exists public.story_replies (
  id uuid primary key default gen_random_uuid(),
  story_id uuid not null references public.stories(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);

create index if not exists story_replies_story_idx on public.story_replies (story_id, created_at desc);
create index if not exists story_replies_user_idx  on public.story_replies (user_id, created_at desc);

alter table public.story_replies enable row level security;
revoke all on public.story_replies from anon, authenticated;
grant select, insert on public.story_replies to authenticated;

-- L'auteur de la story lit les réponses reçues ; l'auteur de la réponse relit les siennes.
drop policy if exists "story replies read" on public.story_replies;
create policy "story replies read" on public.story_replies
  for select to authenticated
  using (
    user_id = (select public.acting_uid())
    or exists (select 1 from public.stories s
                where s.id = story_replies.story_id and s.user_id = (select public.acting_uid()))
  );

-- On ne répond qu'en son propre nom, et seulement à une story qui n'a pas expiré.
drop policy if exists "story replies insert" on public.story_replies;
create policy "story replies insert" on public.story_replies
  for insert to authenticated
  with check (
    user_id = (select public.acting_uid())
    and exists (select 1 from public.stories s
                 where s.id = story_replies.story_id and s.expires_at > now())
  );

-- Suppression réservée à l'auteur de la réponse (retrait de son message).
drop policy if exists "story replies delete" on public.story_replies;
create policy "story replies delete" on public.story_replies
  for delete to authenticated
  using (user_id = (select public.acting_uid()));
grant delete on public.story_replies to authenticated;

-- ---------- Vérification embarquée ----------
do $verif$
begin
  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relname = 'story_replies' and c.relrowsecurity) then
    raise exception 'migration 46 : RLS non activée sur story_replies';
  end if;
  if (select count(*) from pg_policies where schemaname = 'public' and tablename = 'story_replies') < 3 then
    raise exception 'migration 46 : politiques manquantes sur story_replies';
  end if;
end $verif$;

commit;
