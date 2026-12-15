-- 43 — Suppressions de messagerie : « pour soi » (masquage) et retrait pour tous.
-- Aucune ligne messages/conversations n'est supprimée physiquement : les données
-- des autres participants restent intactes (blocage/signalement inchangés).

-- État par participant : conversation masquée + historique effacé pour soi.
alter table public.conversation_members
  add column if not exists hidden_at timestamptz,
  add column if not exists cleared_before timestamptz;

-- Retrait pour tout le monde : la ligne reste, le contenu est effacé.
alter table public.messages
  add column if not exists retracted_at timestamptz;

-- « Supprimer pour moi » : une ligne par (message, utilisateur).
create table if not exists public.message_user_deletions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id    uuid not null,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
alter table public.message_user_deletions enable row level security;

create index if not exists message_user_deletions_user_idx
  on public.message_user_deletions (user_id);

drop policy if exists "mud read own" on public.message_user_deletions;
create policy "mud read own" on public.message_user_deletions
  for select to authenticated
  using (user_id = public.acting_uid());

drop policy if exists "mud insert own" on public.message_user_deletions;
create policy "mud insert own" on public.message_user_deletions
  for insert to authenticated
  with check (
    user_id = public.acting_uid()
    and exists (select 1 from public.messages m
                where m.id = message_user_deletions.message_id
                  and public.is_conversation_member(m.conversation_id))
  );

drop policy if exists "mud delete own" on public.message_user_deletions;
create policy "mud delete own" on public.message_user_deletions
  for delete to authenticated
  using (user_id = public.acting_uid());

grant select, insert, delete on public.message_user_deletions to authenticated;

-- Lectures : conversation masquée exclue tant qu'aucun message plus récent
-- que hidden_at n'est arrivé (last_message_at > hidden_at => réapparition).
drop policy if exists "conv member read" on public.conversations;
create policy "conv member read" on public.conversations
  for select to public
  using (
    public.is_conversation_member(id)
    and not exists (
      select 1 from public.conversation_members m
      where m.conversation_id = conversations.id
        and m.user_id = public.acting_uid()
        and m.hidden_at is not null
        and conversations.last_message_at <= m.hidden_at)
  );

-- Messages : jamais ceux supprimés pour soi, ni l'historique antérieur à cleared_before.
drop policy if exists "messages member read" on public.messages;
create policy "messages member read" on public.messages
  for select to public
  using (
    public.is_conversation_member(conversation_id)
    and not exists (
      select 1 from public.message_user_deletions d
      where d.message_id = messages.id
        and d.user_id = public.acting_uid())
    and not exists (
      select 1 from public.conversation_members m
      where m.conversation_id = messages.conversation_id
        and m.user_id = public.acting_uid()
        and m.cleared_before is not null
        and messages.created_at <= m.cleared_before)
  );

-- Masquer une conversation pour soi seul (DM et groupes).
create or replace function public.hide_conversation(p_conversation uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.acting_uid();
begin
  if me is null then raise exception 'not_signed_in' using errcode = '42501'; end if;
  if not public.is_conversation_member(p_conversation) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  update public.conversation_members
     set hidden_at = now(), cleared_before = now()
   where conversation_id = p_conversation and user_id = me;
end $$;

-- Supprimer des messages pour soi seul (ignore les ids hors de ses conversations).
create or replace function public.delete_messages_for_me(p_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.acting_uid();
begin
  if me is null then raise exception 'not_signed_in' using errcode = '42501'; end if;
  insert into public.message_user_deletions (message_id, user_id)
  select m.id, me
    from public.messages m
   where m.id = any (coalesce(p_ids, '{}'::uuid[]))
     and public.is_conversation_member(m.conversation_id)
  on conflict (message_id, user_id) do nothing;
end $$;

-- Retirer un message pour tout le monde : expéditeur seul.
-- Le contenu disparaît de la ligne (le fichier du bucket reste orphelin, signalé
-- côté app : aucun accès storage n'est fait ici). Les signalements ne copient pas
-- le contenu des messages, rien d'autre n'est touché.
create or replace function public.retract_message(p_message uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.acting_uid();
  r record;
begin
  if me is null then raise exception 'not_signed_in' using errcode = '42501'; end if;
  select * into r from public.messages where id = p_message;
  if not found then raise exception 'message_not_found' using errcode = '42501'; end if;
  if r.sender_id <> me then raise exception 'not_the_sender' using errcode = '42501'; end if;
  if r.retracted_at is not null then return; end if;
  update public.messages
     set body = '', media_url = null, media_path = null, media_kind = null,
         media_thumb_path = null, media_duration = null, shared_post_id = null,
         retracted_at = now()
   where id = p_message;
  update public.conversations
     set last_message_preview = 'Message supprimé'
   where id = r.conversation_id and last_message_at = r.created_at;
end $$;

revoke all on function public.hide_conversation(uuid),
  public.delete_messages_for_me(uuid[]), public.retract_message(uuid)
  from public, anon;
grant execute on function public.hide_conversation(uuid),
  public.delete_messages_for_me(uuid[]), public.retract_message(uuid)
  to authenticated, service_role;
