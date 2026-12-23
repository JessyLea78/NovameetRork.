-- Tests de la migration 51 : un compte authentifié non-OWNER ne peut pas usurper
-- les droits OWNER avec des tables temporaires ; le vrai OWNER conserve ses accès.
--
-- À exécuter sur une base avec : migrations 45 + 50, les fonctions de parrainage
-- (migration 20) et, pour comparer, avec ou sans la 51.
--   psql -d <base> -f ci/local-pg/test_owner_51.sql
alter table auth.users add column if not exists created_at timestamptz default now();

-- Fixture : OWNER (c000…00), intrus authentifié (c000…01), fondateur (c000…00f),
-- filleul parrainé en attente (c000…02).
insert into auth.users(id, email, email_confirmed_at, last_sign_in_at, created_at) values
 ('c0000000-0000-0000-0000-00000000000c','owner.51@example.com',   now(), now(), now()),
 ('c0000000-0000-0000-0000-000000000001','intrus.51@example.com',  now(), now(), now()),
 ('c0000000-0000-0000-0000-00000000000f','fond.51@example.com',    now(), now(), now()),
 ('c0000000-0000-0000-0000-000000000002','filleul.51@example.com', now(), now(), now())
on conflict do nothing;
insert into app_roles(user_id, role, founder_number)
 select 'c0000000-0000-0000-0000-00000000000c','owner',1
 where not exists (select 1 from app_roles where role = 'owner');
insert into app_roles(user_id, role, founder_number)
 select 'c0000000-0000-0000-0000-00000000000f','founder',93
 where not exists (select 1 from app_roles where user_id = 'c0000000-0000-0000-0000-00000000000f');
insert into profiles(id, username, display_name) values
 ('c0000000-0000-0000-0000-00000000000c','owner_51','Owner 51'),
 ('c0000000-0000-0000-0000-000000000001','intrus_51','Intrus 51'),
 ('c0000000-0000-0000-0000-00000000000f','fond_51','Fond 51'),
 ('c0000000-0000-0000-0000-000000000002','filleul_51','Filleul 51')
on conflict (id) do nothing;
insert into referrals(referrer_id, referred_id, status) values
 ('c0000000-0000-0000-0000-00000000000f','c0000000-0000-0000-0000-000000000002','pending')
on conflict (referred_id) do nothing;

-- ---------------------------------------------------------------------------
-- 1) INTRUS : tables temporaires piégées + appels aux contrôles OWNER
-- ---------------------------------------------------------------------------
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','c0000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claim.role','authenticated', true);
create temp table app_roles(user_id uuid, role text, founder_number int);
insert into app_roles values ('c0000000-0000-0000-0000-000000000001','owner',1);

do $$
begin
  begin
    perform public.assert_owner();
    raise notice '% : ECHEC %', rpad('1. garde-fou OWNER non usurpable', 56), 'assert_owner a accepte';
  exception when others then
    raise notice '% : % %', rpad('1. garde-fou OWNER non usurpable', 56),
      case when sqlerrm = 'forbidden' then 'PASS' else 'ECHEC' end, sqlerrm;
  end;

  begin
    if public.is_owner(auth.uid()) then
      raise notice '% : ECHEC %', rpad('2. is_owner ne reconnait pas l''intrus', 56), 'true';
    else
      raise notice '% : PASS %', rpad('2. is_owner ne reconnait pas l''intrus', 56), 'false';
    end if;
  exception when others then
    raise notice '% : % %', rpad('2. is_owner ne reconnait pas l''intrus', 56), 'ECHEC', sqlerrm;
  end;

  begin
    perform public.set_referral_status('c0000000-0000-0000-0000-000000000002', 'validated', 'usurpation');
    raise notice '% : ECHEC %', rpad('3. action OWNER (parrainage) refusee', 56), 'mise a jour acceptee';
  exception when others then
    raise notice '% : % %', rpad('3. action OWNER (parrainage) refusee', 56),
      case when sqlerrm = 'forbidden' then 'PASS' else 'ECHEC' end, sqlerrm;
  end;

  begin
    perform public.owner_referral_overview();
    raise notice '% : ECHEC %', rpad('4. vue globale OWNER refusee', 56), 'acces accorde';
  exception when others then
    raise notice '% : % %', rpad('4. vue globale OWNER refusee', 56),
      case when sqlerrm = 'forbidden' then 'PASS' else 'ECHEC' end, sqlerrm;
  end;
end $$;
rollback;

-- Le parrainage réel n'a pas bougé.
do $$
declare st text;
begin
  select status into st from referrals where referred_id = 'c0000000-0000-0000-0000-000000000002';
  raise notice '% : % %', rpad('5. parrainage réel inchangé', 56),
    case when st = 'pending' then 'PASS' else 'ECHEC' end, coalesce(st,'absent');
end $$;

-- ---------------------------------------------------------------------------
-- 2) VRAI OWNER : aucun accès perdu (sans table temporaire)
-- ---------------------------------------------------------------------------
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','c0000000-0000-0000-0000-00000000000c', true);
select set_config('request.jwt.claim.role','authenticated', true);

do $$
declare v int;
begin
  begin
    perform public.assert_owner();
    raise notice '% : PASS', rpad('6. OWNER : assert_owner accepte', 56);
  exception when others then
    raise notice '% : ECHEC %', rpad('6. OWNER : assert_owner accepte', 56), sqlerrm;
  end;

  if public.is_owner(auth.uid()) then
    raise notice '% : PASS', rpad('7. OWNER : is_owner = true', 56);
  else
    raise notice '% : ECHEC', rpad('7. OWNER : is_owner = true', 56);
  end if;

  begin
    perform public.set_referral_status('c0000000-0000-0000-0000-000000000002', 'validated', 'validation legitime');
    raise notice '% : PASS', rpad('8. OWNER : action OWNER toujours possible', 56);
  exception when others then
    raise notice '% : ECHEC %', rpad('8. OWNER : action OWNER toujours possible', 56), sqlerrm;
  end;

  begin
    select count(*) into v from public.owner_referral_overview();
    raise notice '% : % %', rpad('9. OWNER : vue globale accessible', 56),
      case when v >= 1 then 'PASS' else 'ECHEC' end, format('lignes=%s', v);
  exception when others then
    raise notice '% : ECHEC %', rpad('9. OWNER : vue globale accessible', 56), sqlerrm;
  end;
end $$;
rollback;

-- Le parrainage réel a bien été validé par le OWNER ? (rollback volontaire ici)
do $$
declare st text;
begin
  select status into st from referrals where referred_id = 'c0000000-0000-0000-0000-000000000002';
  raise notice '% : % %', rpad('10. état réel du parrainage (transaction annulée)', 56), 'INFO', coalesce(st,'absent');
end $$;

-- ---------------------------------------------------------------------------
-- 3) OWNER avec des tables temporaires piégées présentes dans la session :
--    il doit garder SES accès réels (pg_temp est en dernier, pas prioritaire).
-- ---------------------------------------------------------------------------
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','c0000000-0000-0000-0000-00000000000c', true);
select set_config('request.jwt.claim.role','authenticated', true);
create temp table app_roles(user_id uuid, role text, founder_number int);
insert into app_roles values ('c0000000-0000-0000-0000-000000000001','owner',1);
create temp table referrals(referred_id uuid, referrer_id uuid, status text, created_at timestamptz);
insert into referrals values ('c0000000-0000-0000-0000-0000000000ff','c0000000-0000-0000-0000-000000000001','validated', now());

do $$
declare v int;
begin
  begin
    select count(*) into v from public.owner_referral_overview();
    raise notice '% : % %', rpad('11. OWNER non affecté par des tables piégées', 56),
      case when v >= 1 then 'PASS' else 'ECHEC' end, format('lignes=%s', v);
  exception when others then
    raise notice '% : ECHEC %', rpad('11. OWNER non affecté par des tables piégées', 56), sqlerrm;
  end;
end $$;
rollback;

-- ---------------------------------------------------------------------------
-- 4) Inventaire : toute fonction du périmètre présente ici a pg_temp en dernier
-- ---------------------------------------------------------------------------
do $$
declare
  perimetre text[] := array['is_owner','assert_owner','set_referral_status','founders_count',
    'profile_stats','my_identities','guard_birth_date','set_feature_flag','set_seasonal_theme',
    'start_live','owner_overview','owner_user_detail','owner_sessions','owner_revoke_session',
    'owner_search_users','owner_audit_log','owner_network_stats','owner_founders',
    'owner_2fa_recovery_status','admin_suspend_user','assign_personal_founder',
    'create_editorial_profile','revoke_founder_invitation','review_birth_date_correction'];
  r record; cfg text; mauvaises text := '';
begin
  for r in select p.oid, p.proname, p.proconfig from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.proname = any (perimetre)
  loop
    cfg := coalesce(array_to_string(r.proconfig, ','), '');
    if cfg !~* 'search_path=[^,]*,\s*pg_temp\s*$' then
      mauvaises := mauvaises || ' ' || r.proname;
    end if;
  end loop;
  raise notice '% : % %', rpad('12. inventaire durci (pg_temp en dernier)', 56),
    case when mauvaises = '' then 'PASS' else 'ECHEC' end, nullif(mauvaises, '');
end $$;
