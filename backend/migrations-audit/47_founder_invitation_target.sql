-- 47 — Invitation fondateur rattachée à un profil (lot 4)
-- NON APPLIQUÉE : ce fichier est versionné pour revue, comme les migrations 45 et 46.
-- Objet : permettre à un OWNER d'inviter une personne précise trouvée par nom ou
-- identifiant de profil, sans changer le mécanisme existant (jeton partageable + RPC
-- `create_founder_invitation`), qui reste la voie par défaut.

alter table founder_invitations
  add column if not exists invited_user_id uuid references profiles(id) on delete set null;

create index if not exists founder_invitations_invited_user_id_idx
  on founder_invitations (invited_user_id);

comment on column founder_invitations.invited_user_id is
  'Profil visé quand l''invitation est adressée à quelqu''un de précis. NULL pour une invitation partageable.';

-- Crée une invitation adressée à un profil existant. Réservé aux OWNER.
create or replace function public.create_founder_invitation_for_user(
  p_user_id uuid,
  p_note text default null
) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare
  me uuid := auth.uid();
  -- Même génération de jeton que `create_founder_invitation` (migration 16) :
  -- pas de pgcrypto dans ce projet, `gen_random_uuid()` et `sha256(bytea)` sont natifs.
  raw text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  new_id uuid;
begin
  perform assert_owner();

  if p_user_id is null then
    raise exception 'profile_required';
  end if;
  if not exists (select 1 from profiles where id = p_user_id) then
    raise exception 'profile_not_found';
  end if;
  -- Une seule invitation active par personne : évite les doublons et les doubles e-mails.
  if exists (
    select 1 from founder_invitations
    where invited_user_id = p_user_id and used_at is null and revoked_at is null
  ) then
    raise exception 'invitation_deja_active';
  end if;

  insert into founder_invitations (created_by, token_hash, note, invited_user_id, expires_at)
  values (
    me,
    sha256(convert_to(raw, 'UTF8')),
    left(coalesce(btrim(p_note), ''), 120),
    p_user_id,
    now() + interval '30 days'
  )
  returning id into new_id;

  return new_id;
end $$;

revoke all on function public.create_founder_invitation_for_user(uuid, text) from public;
grant execute on function public.create_founder_invitation_for_user(uuid, text) to authenticated;

-- La liste OWNER expose désormais la cible (identifiant + nom lisible).
drop function if exists public.owner_founder_invitations();
create function public.owner_founder_invitations() returns table(
  id uuid, note text, created_at timestamptz, expires_at timestamptz,
  used_by uuid, used_at timestamptz, revoked_at timestamptz,
  invited_user_id uuid, invited_username text)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform assert_owner();
  return query
    select i.id, i.note, i.created_at, i.expires_at, i.used_by, i.used_at, i.revoked_at,
           i.invited_user_id, p.username
    from founder_invitations i
    left join profiles p on p.id = i.invited_user_id
    order by i.created_at desc
    limit 100;
end $$;

revoke all on function public.owner_founder_invitations() from public;
grant execute on function public.owner_founder_invitations() to authenticated;

-- Vérification embarquée (échoue si la migration n'a pas tenu ses promesses).
do $verif$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'founder_invitations'
      and column_name = 'invited_user_id'
  ) then
    raise exception 'verif: colonne invited_user_id absente';
  end if;
  if not exists (
    select 1 from pg_proc where proname = 'create_founder_invitation_for_user'
  ) then
    raise exception 'verif: RPC create_founder_invitation_for_user absente';
  end if;
  -- La fonction existante ne doit pas avoir été cassée.
  if not exists (select 1 from pg_proc where proname = 'create_founder_invitation') then
    raise exception 'verif: RPC create_founder_invitation (existant) disparue';
  end if;
end
$verif$;
