-- Tests réels de la migration 49 (invitations adressées, enveloppe, accept/refus, reward).
alter table auth.users add column if not exists created_at timestamptz default now();
insert into auth.users(id, email, email_confirmed_at, created_at) values
 ('11111111-1111-1111-1111-111111111111','novameet.contact@gmail.com', now(), now() - interval '90 days'),
 ('22222222-2222-2222-2222-222222222222','invite@example.com', now(), now() - interval '40 days'),
 ('33333333-3333-3333-3333-333333333333','fondateur@example.com', now(), now() - interval '60 days'),
 ('44444444-4444-4444-4444-444444444444','curieux@example.com', now(), now() - interval '10 days')
on conflict do nothing;
insert into app_roles(user_id, role, founder_number)
 select '11111111-1111-1111-1111-111111111111','owner',1
 where not exists (select 1 from app_roles where role='owner');
insert into app_roles(user_id, role, founder_number)
 select '33333333-3333-3333-3333-333333333333','founder',3
 where not exists (select 1 from app_roles where founder_number=3);
insert into profiles(id, username, display_name, is_editorial) values
 ('11111111-1111-1111-1111-111111111111','novameet','NovaMeet',false),
 ('22222222-2222-2222-2222-222222222222','invite','Personne invitée',false),
 ('33333333-3333-3333-3333-333333333333','fondateur','Fondateur 003',false),
 ('44444444-4444-4444-4444-444444444444','curieux','Curieux',false)
on conflict (id) do update set username = excluded.username, display_name = excluded.display_name;

-- Événements réels pour le Nova Reward du fondateur 003
insert into posts(id, user_id, kind, created_at) values
 ('aaaaaaaa-0000-0000-0000-000000000001','33333333-3333-3333-3333-333333333333','photo', now() - interval '2 days'),
 ('aaaaaaaa-0000-0000-0000-000000000002','33333333-3333-3333-3333-333333333333','photo', now() - interval '45 days')
on conflict do nothing;
insert into post_view_days(post_id, day, views) values
 ('aaaaaaaa-0000-0000-0000-000000000001', current_date - 2, 120),
 ('aaaaaaaa-0000-0000-0000-000000000002', current_date - 45, 80);
insert into likes(post_id, user_id, created_at) values
 ('aaaaaaaa-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222', now() - interval '1 day'),
 ('aaaaaaaa-0000-0000-0000-000000000002','22222222-2222-2222-2222-222222222222', now() - interval '40 days');
insert into comments(post_id, user_id, created_at) values
 ('aaaaaaaa-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222', now() - interval '1 day');
insert into follows(follower_id, following_id, created_at) values
 ('22222222-2222-2222-2222-222222222222','33333333-3333-3333-3333-333333333333', now() - interval '3 days');
insert into profile_visits(profile_id, day) values ('33333333-3333-3333-3333-333333333333', current_date - 1);
insert into post_shares(post_id, day) values ('aaaaaaaa-0000-0000-0000-000000000001', current_date - 2);
insert into referrals(referrer_id, referred_id, status) values
 ('33333333-3333-3333-3333-333333333333','44444444-4444-4444-4444-444444444444','validated'),
 ('33333333-3333-3333-3333-333333333333','22222222-2222-2222-2222-222222222222','pending');

create or replace function pg_temp.session(p_sub text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_sub, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role','authenticated','aal','aal1')::text, true);
end $$;
create or replace function pg_temp.report(p_name text, p_ok boolean, p_detail text default '') returns void
language plpgsql as $$ begin
  raise notice '% : % %', rpad(p_name, 54), case when p_ok then 'PASS' else 'ECHEC' end, p_detail; end $$;

do $$
declare inv uuid; nb int; row_ok boolean;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  inv := public.create_founder_invitation_for_user('22222222-2222-2222-2222-222222222222', 'Bienvenue');
  select count(*) into nb from notifications where user_id='22222222-2222-2222-2222-222222222222'
    and kind='founder_invitation' and coalesce(read,false)=false;
  perform pg_temp.report('1. OWNER invite une personne precise', inv is not null, inv::text);
  perform pg_temp.report('2. notification reelle creee pour l invite', nb = 1, 'notifications=' || nb);
  begin
    perform public.create_founder_invitation_for_user('22222222-2222-2222-2222-222222222222', 'doublon');
    perform pg_temp.report('   pas de doublon d invitation active', false, 'aucune erreur');
  exception when others then
    perform pg_temp.report('   pas de doublon d invitation active', sqlerrm='invitation_deja_active', sqlerrm);
  end;
end $$;

do $$
declare v record; nb int;
begin
  perform pg_temp.session('22222222-2222-2222-2222-222222222222');
  select * into v from public.my_founder_invitations() limit 1;
  perform pg_temp.report('3. l invite voit l enveloppe', v.id is not null and v.statut='en_attente',
    coalesce(v.statut,'null'));
  perform pg_temp.report('   expediteur et date fournis', v.sender_username='novameet' and v.created_at is not null,
    coalesce(v.sender_username,'null'));
  perform pg_temp.report('   indicateur non lu', v.unread = true, v.unread::text);
  perform public.mark_founder_invitation_seen(v.id);
  select * into v from public.my_founder_invitations() limit 1;
  perform pg_temp.report('   marquee comme lue', v.unread = false, v.unread::text);
end $$;

do $$
declare inv uuid; res jsonb; num int; nb int; v record;
begin
  perform pg_temp.session('22222222-2222-2222-2222-222222222222');
  select id into inv from founder_invitations where invited_user_id='22222222-2222-2222-2222-222222222222' limit 1;
  res := public.accept_founder_invitation(inv);
  num := (res->>'founder_number')::int;
  select founder_number into v from app_roles where user_id='22222222-2222-2222-2222-222222222222' limit 1;
  perform pg_temp.report('4. acceptation attribue le statut fondateur', res->>'role'='founder' and num=4, 'numero=' || num);
  select count(*) into nb from notifications where kind='founder_accepted';
  perform pg_temp.report('5. le OWNER est notifie de l acceptation', nb = 1, 'notifications=' || nb);
  begin
    perform public.accept_founder_invitation(inv);
    perform pg_temp.report('   double acceptation refusee', false, 'aucune erreur');
  exception when others then
    perform pg_temp.report('   double acceptation refusee', sqlerrm='invitation_deja_acceptee', sqlerrm);
  end;
end $$;

do $$
declare inv uuid;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  inv := public.create_founder_invitation_for_user('44444444-4444-4444-4444-444444444444', null);
  perform pg_temp.session('33333333-3333-3333-3333-333333333333');
  begin
    perform public.accept_founder_invitation(inv);
    perform pg_temp.report('6. un tiers ne peut pas accepter', false, 'accepte par erreur');
  exception when others then
    perform pg_temp.report('6. un tiers ne peut pas accepter', sqlerrm='invitation_reservee', sqlerrm);
  end;

  perform pg_temp.session('44444444-4444-4444-4444-444444444444');
  perform public.refuse_founder_invitation(inv, 'Pas disponible');
  perform pg_temp.report('7. refus enregistre', exists(select 1 from founder_invitations where id=inv and refused_at is not null), '');
  perform pg_temp.report('   refus notifie au OWNER', exists(select 1 from notifications where kind='founder_refused'), '');
  begin
    perform public.accept_founder_invitation(inv);
    perform pg_temp.report('   acceptation apres refus bloquee', false, 'acceptee');
  exception when others then
    perform pg_temp.report('   acceptation apres refus bloquee', sqlerrm='invitation_refusee', sqlerrm);
  end;
end $$;

do $$
declare j jsonb; code text; res jsonb; v record;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  j := public.create_founder_invitation_share('Invitation partagee');
  code := j->>'code';
  perform pg_temp.report('8. code court partageable (8 caracteres)', length(code) = 8, code);
  select * into v from public.owner_founder_invitations() where short_code = code limit 1;
  perform pg_temp.report('   statut visible par le OWNER', v.statut='en_attente', coalesce(v.statut,'null'));

  perform pg_temp.session('44444444-4444-4444-4444-444444444444');
  res := public.claim_founder_code('ZZZZZZZZ');
  perform pg_temp.report('   code invalide refuse', (res->>'ok')='false' and (res->>'reason')='invalid_invitation', res::text);
  res := public.claim_founder_code(code);
  perform pg_temp.report('   code valide attribue le statut', (res->>'ok')='true' and res->>'role'='founder', res::text);
end $$;

do $$
declare r jsonb; r2 jsonb;
begin
  perform pg_temp.session('33333333-3333-3333-3333-333333333333');
  r := public.founder_reward();
  perform pg_temp.report('11. reward 30 jours = evenements reels',
    (r->'window'->>'views')::int = 120 and (r->'window'->>'interactions')::int = 2
    and (r->'window'->>'new_followers')::int = 1 and (r->'window'->>'shares')::int = 1,
    (r->'window')::text);
  perform pg_temp.report('    depuis la creation', (r->'lifetime'->>'views')::int = 200
    and (r->'lifetime'->>'posts')::int = 2, (r->'lifetime')::text);
  perform pg_temp.report('    parrainages reels', (r->'referrals'->>'total')::int = 2
    and (r->'referrals'->>'validated')::int = 1 and (r->'referrals'->>'pending')::int = 1,
    (r->'referrals')::text);
  perform pg_temp.report('    monetisation annoncee inactive', r->>'monetization'='bientot_disponible', '');

  perform pg_temp.session('22222222-2222-2222-2222-222222222222');
  begin
    perform public.founder_reward('33333333-3333-3333-3333-333333333333');
    perform pg_temp.report('12. un fondateur ne voit pas un autre fondateur', false, 'acces accorde');
  exception when others then
    perform pg_temp.report('12. un fondateur ne voit pas un autre fondateur', sqlerrm='forbidden', sqlerrm);
  end;
  begin
    perform public.owner_founders_reward();
    perform pg_temp.report('    vue globale refusee a un fondateur', false, 'acces accorde');
  exception when others then
    perform pg_temp.report('    vue globale refusee a un fondateur', sqlerrm='forbidden', sqlerrm);
  end;

  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  r2 := public.founder_reward('33333333-3333-3333-3333-333333333333');
  perform pg_temp.report('13. le OWNER voit les chiffres d un fondateur', (r2->'lifetime'->>'views')::int = 200, '');
end $$;

do $$
declare nb int;
begin
  perform pg_temp.session('22222222-2222-2222-2222-222222222222');
  begin
    perform public.owner_founder_invitations();
    perform pg_temp.report('14. suivi des invitations reserve au OWNER', false, 'acces accorde');
  exception when others then
    perform pg_temp.report('14. suivi des invitations reserve au OWNER', sqlerrm='forbidden', sqlerrm);
  end;
  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  select count(*) into nb from public.owner_founder_invitations();
  perform pg_temp.report('    le OWNER voit tous les statuts', nb >= 3, 'invitations=' || nb);
end $$;

-- Sécurité du code court : usage unique, expiration, limitation des tentatives
do $$
declare j jsonb; code text; i int; ok int := 0;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  j := public.create_founder_invitation_share(null);
  code := j->>'code';

  insert into auth.users(id, email, email_confirmed_at) values
    ('77777777-7777-7777-7777-777777777777','brute@example.com', now()) on conflict do nothing;
  insert into profiles(id, username) values ('77777777-7777-7777-7777-777777777777','brute')
    on conflict (id) do nothing;
  perform pg_temp.session('77777777-7777-7777-7777-777777777777');
  for i in 1..5 loop
    begin perform public.claim_founder_code('AAAA' || i || 'AAA');
    exception when others then null; end;
  end loop;
  begin
    perform public.claim_founder_code(code);
    perform pg_temp.report('15. 5 echecs bloquent les tentatives (42901)', false, 'non bloque');
  exception when others then
    perform pg_temp.report('15. 5 echecs bloquent les tentatives (42901)',
      sqlstate = '42901' or sqlerrm = 'too_many_attempts', sqlerrm);
  end;
end $$;

do $$
declare j jsonb; res jsonb; v record;
begin
  -- Nouvel utilisateur pour ne pas etre bloque par la limitation
  insert into auth.users(id, email, email_confirmed_at) values
    ('55555555-5555-5555-5555-555555555555','autre@example.com', now()) on conflict do nothing;
  insert into profiles(id, username) values ('55555555-5555-5555-5555-555555555555','autre')
    on conflict (id) do nothing;

  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  j := public.create_founder_invitation_share('usage unique');
  perform pg_temp.session('55555555-5555-5555-5555-555555555555');
  res := public.claim_founder_code(j->>'code');
  perform pg_temp.report('16. code valide -> statut fondeur', (res->>'ok')='true' and res->>'role' = 'founder', res::text);
  res := public.claim_founder_code(j->>'code');
  perform pg_temp.report('    code a usage unique', (res->>'ok')='false', res::text);
end $$;

do $$
declare j jsonb; res jsonb;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  j := public.create_founder_invitation_share('expire');
  update founder_invitations set expires_at = now() - interval '1 day' where short_code = j->>'code';
  insert into auth.users(id, email, email_confirmed_at) values
    ('66666666-6666-6666-6666-666666666666','tardif@example.com', now()) on conflict do nothing;
  insert into profiles(id, username) values ('66666666-6666-6666-6666-666666666666','tardif')
    on conflict (id) do nothing;
  perform pg_temp.session('66666666-6666-6666-6666-666666666666');
  res := public.claim_founder_code(j->>'code');
  perform pg_temp.report('17. code expire refuse', (res->>'ok')='false' and (res->>'reason')='invalid_invitation', res::text);
end $$;
