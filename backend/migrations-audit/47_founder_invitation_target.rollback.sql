-- Rollback de la migration 47 (lot 4). Remet la liste OWNER dans sa forme d'origine
-- et supprime la RPC adressée à un profil. La RPC `create_founder_invitation` existante
-- n'est jamais touchée.

drop function if exists public.create_founder_invitation_for_user(uuid, text);

drop function if exists public.owner_founder_invitations();
create function public.owner_founder_invitations() returns table(
  id uuid, note text, created_at timestamptz, expires_at timestamptz,
  used_by uuid, used_at timestamptz, revoked_at timestamptz)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform assert_owner();
  return query
    select i.id, i.note, i.created_at, i.expires_at, i.used_by, i.used_at, i.revoked_at
    from founder_invitations i order by i.created_at desc limit 100;
end $$;

drop index if exists founder_invitations_invited_user_id_idx;
alter table founder_invitations drop column if exists invited_user_id;
