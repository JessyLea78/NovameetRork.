-- 49 : invitations fondateur adressées, enveloppe numérique, acceptation/refus,
--      code court partageable et Nova Reward par rôle.
--
-- Aucune migration antérieure n'est modifiée (45 et 48 restent telles quelles).
-- Tout est additif ; le rollback 49_...rollback.sql remet l'état antérieur.
-- Sécurité : chaque fonction est SECURITY DEFINER avec `set search_path`,
-- vérifie elle-même l'identité (auth.uid()), ne rend jamais un rôle sans
-- invitation valide adressée à l'appelant, et n'expose aucune donnée d'un autre compte.
begin;

-- =====================================================================
-- 1) État d'une invitation : vue, refus
-- =====================================================================
alter table public.founder_invitations
  add column if not exists viewed_at timestamptz,
  add column if not exists refused_at timestamptz,
  add column if not exists refused_reason text check (char_length(refused_reason) <= 300),
  add column if not exists short_code text;

comment on column public.founder_invitations.refused_at is
  'Date du refus par la personne invitée. Une invitation refusée ne peut plus être acceptée.';
comment on column public.founder_invitations.short_code is
  'Code court (8 caractères) des invitations partageables. Le jeton long reste valable.';

create unique index if not exists founder_invitations_short_code_idx
  on public.founder_invitations (short_code) where short_code is not null;

-- Limitation des tentatives de code : journal interne, inaccessible aux clients.
create table if not exists public.founder_code_attempts (
  id bigserial primary key,
  user_id uuid not null,
  attempted_at timestamptz not null default now(),
  ok boolean not null default false
);
create index if not exists founder_code_attempts_idx
  on public.founder_code_attempts (user_id, attempted_at desc);
alter table public.founder_code_attempts enable row level security;
revoke all on public.founder_code_attempts from anon, authenticated;
comment on table public.founder_code_attempts is
  'Journal des tentatives de code d''invitation, écrit uniquement par claim_founder_code(). Aucun accès client.';

create or replace function public.founder_code_rate_limit(p_user uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  select count(*) into n from founder_code_attempts
   where user_id = p_user and ok = false and attempted_at > now() - interval '15 minutes';
  if n >= 5 then
    raise exception 'too_many_attempts' using errcode = '42901';
  end if;
end $$;
revoke all on function public.founder_code_rate_limit(uuid) from public, anon, authenticated;

-- =====================================================================
-- 2) Création d'une invitation adressée : notification réelle à la personne
--    (même signature qu'en 48 : uuid ; le comportement s'ajoute, il ne change pas)
-- =====================================================================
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
  if not exists (select 1 from profiles where id = p_user_id) then
    raise exception 'profile_not_found';
  end if;
  if exists (select 1 from app_roles where user_id = p_user_id) then
    raise exception 'deja_membre';
  end if;
  if exists (
    select 1 from founder_invitations
    where invited_user_id = p_user_id and used_at is null and refused_at is null
      and revoked_at is null and expires_at > now()
  ) then
    raise exception 'invitation_deja_active';
  end if;

  insert into founder_invitations (created_by, token_hash, note, invited_user_id, expires_at)
  values (me, sha256(convert_to(raw, 'UTF8')), left(coalesce(btrim(p_note), ''), 120), p_user_id,
          now() + interval '30 days')
  returning id into new_id;

  -- Enveloppe + indicateur : une seule notification non lue par invitation.
  if not exists (
    select 1 from notifications
    where user_id = p_user_id and actor_id = me and kind = 'founder_invitation'
      and coalesce(read, false) = false
  ) then
    insert into notifications (user_id, actor_id, kind, body)
    values (p_user_id, me, 'founder_invitation',
            'Vous avez reçu une invitation à rejoindre le cercle des fondateurs de NovaMeet.');
  end if;

  return new_id;
end $$;

-- =====================================================================
-- 3) Invitation partageable avec code court lisible
-- =====================================================================
create or replace function public.create_founder_invitation_share(p_note text default null)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  me uuid := auth.uid();
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  raw text;
  code text := '';
  octets bytea;
  i int;
begin
  perform assert_owner();

  -- Jeton long conservé (compatibilité) + code court de 8 caractères affichable.
  raw := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  -- 8 caractères tirés de 16 octets cryptographiques (gen_random_uuid = pg_strong_random),
  -- alphabet de 32 symboles sans I/O/0/1 : 32^8 = 1,1e12 combinaisons (40 bits).
  loop
    octets := uuid_send(gen_random_uuid());
    code := '';
    for i in 0..7 loop
      code := code || substr(alphabet, 1 + (get_byte(octets, i) % 32), 1);
    end loop;
    exit when not exists (select 1 from founder_invitations where short_code = code);
  end loop;

  insert into founder_invitations (created_by, token_hash, short_code, note, expires_at)
  values (me, sha256(convert_to(raw, 'UTF8')), code, left(coalesce(btrim(p_note), ''), 120),
          now() + interval '30 days');

  return jsonb_build_object('code', code, 'token', raw, 'expires_in_days', 30);
end $$;

-- Réception d'un code court (ou d'un jeton long) par la personne invitée.
-- Renvoie TOUJOURS un jsonb : un refus est une réponse métier (`{ok:false, reason}`), pas une
-- exception, afin que le journal des tentatives soit conservé (une exception annulerait
-- l'écriture et rendrait la limitation contournable).
create or replace function public.claim_founder_code(p_code text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare inv founder_invitations%rowtype; n integer; cleaned text;
begin
  if auth.uid() is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if exists (select 1 from app_roles where user_id = auth.uid()) then
    return jsonb_build_object('ok', false, 'reason', 'already_member');
  end if;

  cleaned := upper(btrim(coalesce(p_code, '')));
  if cleaned = '' then
    insert into founder_code_attempts (user_id, ok) values (auth.uid(), false);
    return jsonb_build_object('ok', false, 'reason', 'invalid_invitation');
  end if;

  perform founder_code_rate_limit(auth.uid());

  perform pg_advisory_xact_lock(100100);
  select * into inv from founder_invitations
   where (short_code is not null and short_code = cleaned)
      or token_hash = sha256(convert_to(p_code, 'UTF8'))
   for update;

  if not found or inv.used_at is not null or inv.refused_at is not null
     or inv.revoked_at is not null or inv.expires_at < now() then
    insert into founder_code_attempts (user_id, ok) values (auth.uid(), false);
    return jsonb_build_object('ok', false, 'reason', 'invalid_invitation');
  end if;
  if inv.invited_user_id is not null and inv.invited_user_id <> auth.uid() then
    insert into founder_code_attempts (user_id, ok) values (auth.uid(), false);
    return jsonb_build_object('ok', false, 'reason', 'invitation_reservee');
  end if;

  select min(g) into n from generate_series(3, 100) g
   where not exists (select 1 from app_roles where founder_number = g);
  if n is null then
    return jsonb_build_object('ok', false, 'reason', 'founders_full');
  end if;

  insert into app_roles (user_id, role, founder_number) values (auth.uid(), 'founder', n);
  update founder_invitations set used_by = auth.uid(), used_at = now() where id = inv.id;
  insert into founder_code_attempts (user_id, ok) values (auth.uid(), true);
  delete from founder_code_attempts where user_id = auth.uid() and attempted_at < now() - interval '1 day';
  return jsonb_build_object('ok', true, 'role', 'founder', 'founder_number', n);
end $$;

-- =====================================================================
-- 4) Enveloppe : ce que la personne invitée voit de ses invitations
-- =====================================================================
create or replace function public.my_founder_invitations()
returns table(
  id uuid, note text, created_at timestamptz, expires_at timestamptz,
  viewed_at timestamptz, used_at timestamptz, refused_at timestamptz, revoked_at timestamptz,
  sender_id uuid, sender_username text, sender_display_name text, sender_avatar_url text,
  statut text, unread boolean)
language sql stable security definer set search_path to 'public' as $$
  select i.id, i.note, i.created_at, i.expires_at, i.viewed_at, i.used_at, i.refused_at, i.revoked_at,
         i.created_by, p.username, p.display_name, p.avatar_url,
         case
           when i.used_at is not null then 'acceptee'
           when i.refused_at is not null then 'refusee'
           when i.revoked_at is not null then 'annulee'
           when i.expires_at < now() then 'expiree'
           else 'en_attente'
         end,
         (i.viewed_at is null and i.used_at is null and i.refused_at is null)
  from founder_invitations i
  left join profiles p on p.id = i.created_by
  where i.invited_user_id = auth.uid() or i.used_by = auth.uid()
  order by i.created_at desc
  limit 50;
$$;

create or replace function public.mark_founder_invitation_seen(p_id uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then raise exception 'forbidden' using errcode = '42501'; end if;
  update founder_invitations set viewed_at = coalesce(viewed_at, now())
   where id = p_id and invited_user_id = auth.uid();
end $$;

-- =====================================================================
-- 5) Accepter / refuser (la personne invitée, et elle seule)
-- =====================================================================
create or replace function public.accept_founder_invitation(p_id uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare inv founder_invitations%rowtype; n integer; me uuid := auth.uid();
begin
  if me is null then raise exception 'forbidden' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(100100);

  select * into inv from founder_invitations where id = p_id for update;
  if not found then raise exception 'invitation_introuvable'; end if;
  if inv.invited_user_id is distinct from me then
    raise exception 'invitation_reservee' using errcode = '42501';
  end if;
  if inv.used_at is not null then raise exception 'invitation_deja_acceptee'; end if;
  if inv.refused_at is not null then raise exception 'invitation_refusee'; end if;
  if inv.revoked_at is not null then raise exception 'invitation_annulee'; end if;
  if inv.expires_at < now() then raise exception 'invitation_expiree'; end if;
  if exists (select 1 from app_roles where user_id = me) then raise exception 'already_member'; end if;

  select min(g) into n from generate_series(3, 100) g
   where not exists (select 1 from app_roles where founder_number = g);
  if n is null then raise exception 'founders_full'; end if;

  insert into app_roles (user_id, role, founder_number) values (me, 'founder', n);
  update founder_invitations
     set used_by = me, used_at = now(), viewed_at = coalesce(viewed_at, now())
   where id = p_id;

  insert into notifications (user_id, actor_id, kind, body)
  values (inv.created_by, me, 'founder_accepted',
          'Invitation fondateur acceptée : le nouveau fondateur porte le numéro ' || n || '.');
  return jsonb_build_object('role', 'founder', 'founder_number', n);
end $$;

create or replace function public.refuse_founder_invitation(p_id uuid, p_reason text default null)
returns void
language plpgsql security definer set search_path to 'public' as $$
declare inv founder_invitations%rowtype; me uuid := auth.uid();
begin
  if me is null then raise exception 'forbidden' using errcode = '42501'; end if;
  select * into inv from founder_invitations where id = p_id for update;
  if not found then raise exception 'invitation_introuvable'; end if;
  if inv.invited_user_id is distinct from me then
    raise exception 'invitation_reservee' using errcode = '42501';
  end if;
  if inv.used_at is not null then raise exception 'invitation_deja_acceptee'; end if;

  update founder_invitations
     set refused_at = now(), refused_reason = left(nullif(btrim(coalesce(p_reason, '')), ''), 300),
         viewed_at = coalesce(viewed_at, now())
   where id = p_id;

  insert into notifications (user_id, actor_id, kind, body)
  values (inv.created_by, me, 'founder_refused',
          'Invitation fondateur refusée par la personne invitée.');
end $$;

-- =====================================================================
-- 6) Suivi OWNER : statuts lisibles d'un coup d'œil
-- =====================================================================
drop function if exists public.owner_founder_invitations();
create function public.owner_founder_invitations() returns table(
  id uuid, note text, created_at timestamptz, expires_at timestamptz,
  used_by uuid, used_at timestamptz, revoked_at timestamptz,
  invited_user_id uuid, invited_username text,
  refused_at timestamptz, short_code text, statut text)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform assert_owner();
  return query
    select i.id, i.note, i.created_at, i.expires_at, i.used_by, i.used_at, i.revoked_at,
           i.invited_user_id, p.username, i.refused_at, i.short_code,
           case
             when i.used_at is not null then 'acceptee'
             when i.refused_at is not null then 'refusee'
             when i.revoked_at is not null then 'annulee'
             when i.expires_at < now() then 'expiree'
             else 'en_attente'
           end
    from founder_invitations i
    left join profiles p on p.id = i.invited_user_id
    order by i.created_at desc
    limit 100;
end $$;

-- =====================================================================
-- 7) Nova Reward par rôle : ses propres chiffres, jamais ceux d'un autre
-- =====================================================================
create or replace function public.founder_reward(p_profile uuid default null)
returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare
  target uuid := coalesce(p_profile, auth.uid());
  me uuid := auth.uid();
  since30 date := current_date - 29;
  res jsonb;
begin
  if me is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if target <> me and not public.is_owner(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if not public.is_owner(me)
     and not exists (select 1 from app_roles where user_id = target and role = 'founder') then
    raise exception 'founder_required' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'profile_id', target,
    'member_since', (select u.created_at from auth.users u where u.id = target),
    'window', jsonb_build_object(
      'views', coalesce((select sum(v.views) from post_view_days v join posts p on p.id = v.post_id
                         where p.user_id = target and v.day >= since30), 0),
      'profile_visits', (select count(*) from profile_visits where profile_id = target and day >= since30),
      'followers', (select count(*) from follows where following_id = target),
      'new_followers', (select count(*) from follows where following_id = target and created_at >= since30),
      'posts', (select count(*) from posts where user_id = target and created_at >= since30),
      'interactions', coalesce((select count(*) from likes l join posts p on p.id = l.post_id
                                where p.user_id = target and l.created_at >= since30), 0)
                    + coalesce((select count(*) from comments c join posts p on p.id = c.post_id
                                where p.user_id = target and c.created_at >= since30), 0),
      'shares', coalesce((select count(*) from post_shares s join posts p on p.id = s.post_id
                          where p.user_id = target and s.day >= since30), 0)
    ),
    'lifetime', jsonb_build_object(
      'views', coalesce((select sum(v.views) from post_view_days v join posts p on p.id = v.post_id
                         where p.user_id = target), 0),
      'profile_visits', (select count(*) from profile_visits where profile_id = target),
      'followers', (select count(*) from follows where following_id = target),
      'new_followers', (select count(*) from follows where following_id = target),
      'posts', (select count(*) from posts where user_id = target),
      'interactions', coalesce((select count(*) from likes l join posts p on p.id = l.post_id
                                where p.user_id = target), 0)
                    + coalesce((select count(*) from comments c join posts p on p.id = c.post_id
                                where p.user_id = target), 0),
      'shares', coalesce((select count(*) from post_shares s join posts p on p.id = s.post_id
                          where p.user_id = target), 0)
    ),
    'referrals', jsonb_build_object(
      'total', (select count(*) from referrals where referrer_id = target),
      'pending', (select count(*) from referrals where referrer_id = target and status = 'pending'),
      'validated', (select count(*) from referrals where referrer_id = target and status = 'validated'),
      'rejected', (select count(*) from referrals where referrer_id = target and status = 'rejected')
    ),
    'monetization', 'bientot_disponible'
  ) into res;
  return res;
end $$;

-- Vue globale OWNER : aucun fondateur ne peut l'appeler.
create or replace function public.owner_founders_reward()
returns table(id uuid, username text, display_name text, founder_number int,
              views_30 int, new_followers_30 int, referrals_total int, referrals_validated int)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform assert_owner();
  return query
    select r.user_id, p.username, p.display_name, r.founder_number,
           coalesce((select sum(v.views) from post_view_days v join posts po on po.id = v.post_id
                     where po.user_id = r.user_id and v.day >= current_date - 29), 0)::int,
           (select count(*) from follows f where f.following_id = r.user_id
             and f.created_at >= current_date - 29)::int,
           (select count(*) from referrals rf where rf.referrer_id = r.user_id)::int,
           (select count(*) from referrals rf where rf.referrer_id = r.user_id
             and rf.status = 'validated')::int
    from app_roles r
    left join profiles p on p.id = r.user_id
    where r.role = 'founder'
    order by r.founder_number;
end $$;

-- =====================================================================
-- 8) Droits : rien pour anon, tout pour les comptes connectés (vérifs dans la fonction)
-- =====================================================================
revoke all on function public.create_founder_invitation_for_user(uuid, text) from public, anon;
revoke all on function public.create_founder_invitation_share(text) from public, anon;
revoke all on function public.claim_founder_code(text) from public, anon;
revoke all on function public.my_founder_invitations() from public, anon;
revoke all on function public.mark_founder_invitation_seen(uuid) from public, anon;
revoke all on function public.accept_founder_invitation(uuid) from public, anon;
revoke all on function public.refuse_founder_invitation(uuid, text) from public, anon;
revoke all on function public.owner_founder_invitations() from public, anon;
revoke all on function public.founder_reward(uuid) from public, anon;
revoke all on function public.owner_founders_reward() from public, anon;

grant execute on function public.create_founder_invitation_for_user(uuid, text) to authenticated;
grant execute on function public.create_founder_invitation_share(text) to authenticated;
grant execute on function public.claim_founder_code(text) to authenticated;
grant execute on function public.my_founder_invitations() to authenticated;
grant execute on function public.mark_founder_invitation_seen(uuid) to authenticated;
grant execute on function public.accept_founder_invitation(uuid) to authenticated;
grant execute on function public.refuse_founder_invitation(uuid, text) to authenticated;
grant execute on function public.owner_founder_invitations() to authenticated;
grant execute on function public.founder_reward(uuid) to authenticated;
grant execute on function public.owner_founders_reward() to authenticated;

-- =====================================================================
-- 9) Vérification embarquée : échoue (donc annule tout) si un garde-fou manque
-- =====================================================================
do $verif$
declare n int; corps text;
begin
  select count(*) into n from information_schema.columns
   where table_schema = 'public' and table_name = 'founder_invitations'
     and column_name in ('viewed_at','refused_at','short_code');
  if n <> 3 then raise exception '49 : colonnes de statut d''invitation absentes (%)', n; end if;

  foreach corps in array array[
    'create_founder_invitation_for_user','create_founder_invitation_share','claim_founder_code',
    'my_founder_invitations','mark_founder_invitation_seen','accept_founder_invitation',
    'refuse_founder_invitation','owner_founder_invitations','founder_reward','owner_founders_reward']
  loop
    select count(*) into n from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
     where ns.nspname = 'public' and p.proname = corps;
    if n = 0 then raise exception '49 : fonction % absente', corps; end if;
    select count(*) into n from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
     where ns.nspname = 'public' and p.proname = corps and p.prosecdef
       and p.proconfig is not null;
    if n = 0 then raise exception '49 : % doit être SECURITY DEFINER avec search_path', corps; end if;
  end loop;

  -- Aucune attribution de rôle sans invitation adressée à l'appelant.
  select prosrc into corps from pg_proc where proname = 'accept_founder_invitation' limit 1;
  if corps not ilike '%invited_user_id is distinct from me%' then
    raise exception '49 : acceptation sans contrôle du destinataire';
  end if;
  select count(*) into n from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
   where ns.nspname = 'public' and c.relname = 'founder_code_attempts' and c.relrowsecurity;
  if n = 0 then raise exception '49 : journal des tentatives sans RLS'; end if;
  select prosrc into corps from pg_proc where proname = 'claim_founder_code' limit 1;
  if corps not ilike '%founder_code_rate_limit%' then
    raise exception '49 : code court sans limitation des tentatives';
  end if;
  if corps not ilike '%founder_code_attempts (user_id, ok) values (auth.uid(), false)%' then
    raise exception '49 : tentatives échouées non journalisées';
  end if;
  select prosrc into corps from pg_proc where proname = 'founder_reward' limit 1;
  if corps not ilike '%target <> me and not public.is_owner%' then
    raise exception '49 : founder_reward sans contrôle de propriété';
  end if;
  select prosrc into corps from pg_proc where proname = 'owner_founders_reward' limit 1;
  if corps not ilike '%assert_owner()%' then
    raise exception '49 : vue globale sans contrôle OWNER';
  end if;
end $verif$;

commit;
