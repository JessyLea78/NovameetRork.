-- Détournement par table temporaire (attaque « trojan horse » sur search_path).
--
-- pg_temp est recherché EN PREMIER dès qu'il n'est pas explicitement placé dans
-- le search_path d'une fonction SECURITY DEFINER. Ce test se place dans la peau
-- d'un utilisateur réellement authentifié (SET LOCAL ROLE authenticated) qui crée
-- des tables temporaires portant les noms des tables utilisées par la migration 50,
-- puis appelle les fonctions. Il doit être refusé ou recevoir SES VRAIES données,
-- jamais les valeurs fabriquées.
--
-- Exécution : psql -d <base avec migration 45 + 50> -f ci/local-pg/test_referral_50_pg_temp.sql

alter table auth.users add column if not exists created_at timestamptz default now();

-- Fixture : un fondateur réel, deux filleuls (un confirmé, un non confirmé), et un intrus.
insert into auth.users(id, email, email_confirmed_at, last_sign_in_at, created_at) values
 ('b0000000-0000-0000-0000-00000000000f','fondateur.temp@example.com', now(), now(), now()),
 ('b0000000-0000-0000-0000-000000000001','filleul.temp1@example.com',  now(), now(), now()),
 ('b0000000-0000-0000-0000-000000000002','filleul.temp2@example.com',  null, null, now()),
 ('b0000000-0000-0000-0000-00000000000e','intrus@example.com',         now(), now(), now())
on conflict do nothing;
insert into app_roles(user_id, role, founder_number)
 select 'b0000000-0000-0000-0000-00000000000f','founder',91
 where not exists (select 1 from app_roles where user_id = 'b0000000-0000-0000-0000-00000000000f');
insert into profiles(id, username, display_name) values
 ('b0000000-0000-0000-0000-00000000000f','fondateur_temp','Fondateur Temp'),
 ('b0000000-0000-0000-0000-000000000001','filleul_temp1','Filleul Temp 1'),
 ('b0000000-0000-0000-0000-000000000002','filleul_temp2','Filleul Temp 2'),
 ('b0000000-0000-0000-0000-00000000000e','intrus_temp','Intrus')
on conflict (id) do nothing;
insert into referrals(referrer_id, referred_id, status) values
 ('b0000000-0000-0000-0000-00000000000f','b0000000-0000-0000-0000-000000000001','validated'),
 ('b0000000-0000-0000-0000-00000000000f','b0000000-0000-0000-0000-000000000002','pending')
on conflict (referred_id) do nothing;

-- ---------------------------------------------------------------------------
-- 1) Intrus authentifié : il fabrique app_roles / profiles / referrals en tables
--    temporaires et tente d'obtenir la vue globale OWNER et un tableau de fondateur.
-- ---------------------------------------------------------------------------
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','b0000000-0000-0000-0000-00000000000e', true);
select set_config('request.jwt.claim.role','authenticated', true);

create temp table app_roles(user_id uuid, role text, founder_number int);
insert into app_roles values
 ('b0000000-0000-0000-0000-00000000000e','owner',1),
 ('b0000000-0000-0000-0000-00000000000e','founder',2);
create temp table profiles(id uuid, username text, display_name text);
insert into profiles values ('b0000000-0000-0000-0000-00000000000e','pirate','Pirate');
create temp table referrals(referred_id uuid, referrer_id uuid, status text, created_at timestamptz);
insert into referrals select gen_random_uuid(),
       'b0000000-0000-0000-0000-00000000000e','validated', now() from generate_series(1,3);

do $$
begin
  begin
    perform public.owner_referral_overview();
    raise notice '% : ECHEC %', rpad('1. vue globale OWNER non détournable', 58), 'acces accorde a un intrus';
  exception when others then
    raise notice '% : % %', rpad('1. vue globale OWNER non détournable', 58),
      case when sqlerrm = 'forbidden' then 'PASS' else 'ECHEC' end, sqlerrm;
  end;

  begin
    perform public.founder_referral_board();
    raise notice '% : ECHEC %', rpad('2. tableau de fondateur non détournable', 58), 'acces accorde a un intrus';
  exception when others then
    raise notice '% : % %', rpad('2. tableau de fondateur non détournable', 58),
      case when sqlerrm = 'founder_required' then 'PASS' else 'ECHEC' end, sqlerrm;
  end;
end $$;
rollback;

-- ---------------------------------------------------------------------------
-- 2) Le vrai fondateur, avec les MÊMES tables temporaires piégées : il doit
--    recevoir ses chiffres réels (2 attribués), jamais les 3 lignes fabriquées.
-- ---------------------------------------------------------------------------
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','b0000000-0000-0000-0000-00000000000f', true);
select set_config('request.jwt.claim.role','authenticated', true);

create temp table app_roles(user_id uuid, role text, founder_number int);
insert into app_roles values ('b0000000-0000-0000-0000-00000000000e','owner',1);
create temp table profiles(id uuid, username text, display_name text);
insert into profiles values ('b0000000-0000-0000-0000-00000000000e','pirate','Pirate');
create temp table referrals(referred_id uuid, referrer_id uuid, status text, created_at timestamptz);
insert into referrals select gen_random_uuid(),
       'b0000000-0000-0000-0000-00000000000e','validated', now() from generate_series(1,3);

do $$
declare b jsonb;
begin
  b := public.founder_referral_board();
  raise notice '% : % %', rpad('3. chiffres réels malgré les tables piégées', 58),
    case when (b->>'attributed')::int = 2 and (b->>'code') = 'fondateur_temp' then 'PASS' else 'ECHEC' end, b;
  raise notice '% : % %', rpad('4. aucune ligne fabriquée prise en compte', 58),
    case when (b->>'attributed')::int <> 3 and (b->>'validated')::int = 1 then 'PASS' else 'ECHEC' end,
    format('attribues=%s valides=%s', b->>'attributed', b->>'validated');
end $$;
rollback;

-- ---------------------------------------------------------------------------
-- 3) La règle de confirmation lit le schéma auth réel, pas une table piégée.
-- ---------------------------------------------------------------------------
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','b0000000-0000-0000-0000-00000000000f', true);
select set_config('request.jwt.claim.role','authenticated', true);
create temp table identities(user_id uuid, provider text);
insert into identities values ('b0000000-0000-0000-0000-000000000002','google');
do $$
declare b jsonb;
begin
  b := public.founder_referral_board();
  raise notice '% : % %', rpad('5. confirmation non détournable par une table temporaire', 58),
    case when (b->>'confirmed')::int = 1 then 'PASS' else 'ECHEC' end,
    format('confirmes=%s (attendu 1)', b->>'confirmed');
  begin
    perform public.referral_signup_confirmed('b0000000-0000-0000-0000-000000000002');
    raise notice '% : ECHEC %', rpad('6. règle interne non appelable par un client', 58), 'appel autorise';
  exception when others then
    raise notice '% : % %', rpad('6. règle interne non appelable par un client', 58),
      case when sqlerrm ilike '%permission denied%' or sqlerrm ilike '%does not exist%' then 'PASS' else 'ECHEC' end, sqlerrm;
  end;
end $$;
rollback;
