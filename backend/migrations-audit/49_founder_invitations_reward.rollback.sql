-- Rollback de la migration 49 : remet l'état exact laissé par la 45 + la 48.
-- Idempotent, sans effet sur les données existantes (les invitations créées restent).
begin;

drop function if exists public.founder_code_rate_limit(uuid);
drop function if exists public.owner_founders_reward();
drop function if exists public.founder_reward(uuid);
drop function if exists public.refuse_founder_invitation(uuid, text);
drop function if exists public.accept_founder_invitation(uuid);
drop function if exists public.mark_founder_invitation_seen(uuid);
drop function if exists public.my_founder_invitations();
drop function if exists public.claim_founder_code(text);
drop function if exists public.create_founder_invitation_share(text);
drop function if exists public.owner_founder_invitations();
drop index if exists public.founder_invitations_short_code_idx;
drop table if exists public.founder_code_attempts;

-- Retour à la version 48 de la création d'invitation adressée (sans notification).
create or replace function public.create_founder_invitation_for_user(
  p_user_id uuid,
  p_note text default null
) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare
  me uuid := auth.uid();
  raw text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  new_id uuid;
begin
  perform assert_owner();
  if p_user_id is null then raise exception 'profile_required'; end if;
  if not exists (select 1 from profiles where id = p_user_id) then raise exception 'profile_not_found'; end if;
  if exists (select 1 from founder_invitations
             where invited_user_id = p_user_id and used_at is null and revoked_at is null) then
    raise exception 'invitation_deja_active';
  end if;
  insert into founder_invitations (created_by, token_hash, note, invited_user_id, expires_at)
  values (me, sha256(convert_to(raw, 'UTF8')), left(coalesce(btrim(p_note), ''), 120), p_user_id,
          now() + interval '30 days')
  returning id into new_id;
  return new_id;
end $$;

-- Retour à la version 48 du suivi OWNER.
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

alter table public.founder_invitations
  drop column if exists short_code,
  drop column if exists refused_reason,
  drop column if exists refused_at,
  drop column if exists viewed_at;

commit;
