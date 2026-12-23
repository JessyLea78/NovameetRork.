-- Tests réels de la migration 50 (tableau de parrainage), comptes et événements réels.
alter table auth.users add column if not exists created_at timestamptz default now();
insert into auth.users(id, email, email_confirmed_at, created_at) values
 ('11111111-1111-1111-1111-111111111111','novameet.contact@gmail.com', now(), now() - interval '90 days'),
 ('33333333-3333-3333-3333-333333333333','fondateur@example.com', now(), now() - interval '60 days'),
 ('22222222-2222-2222-2222-222222222222','filleul1@example.com', now(), now()),
 ('44444444-4444-4444-4444-444444444444','filleul2@example.com', null, now()),
 ('55555555-5555-5555-5555-555555555555','filleul3@example.com', now(), now())
on conflict do nothing;
insert into app_roles(user_id, role, founder_number)
 select '11111111-1111-1111-1111-111111111111','owner',1
 where not exists (select 1 from app_roles where role='owner');
insert into app_roles(user_id, role, founder_number)
 select '33333333-3333-3333-3333-333333333333','founder',3
 where not exists (select 1 from app_roles where founder_number=3);
insert into profiles(id, username, display_name) values
 ('11111111-1111-1111-1111-111111111111','novameet','NovaMeet'),
 ('33333333-3333-3333-3333-333333333333','fondateur','Fondateur 003'),
 ('22222222-2222-2222-2222-222222222222','filleul1','Filleul 1'),
 ('44444444-4444-4444-4444-444444444444','filleul2','Filleul 2'),
 ('55555555-5555-5555-5555-555555555555','filleul3','Filleul 3')
on conflict (id) do update set username = excluded.username, display_name = excluded.display_name;

-- Parrainages réels : 2 confirmés (e-mail vérifié) + 1 non confirmé, 1 validé, 1 refusé
insert into referrals(referrer_id, referred_id, status, created_at) values
 ('33333333-3333-3333-3333-333333333333','22222222-2222-2222-2222-222222222222','validated', now() - interval '5 days'),
 ('33333333-3333-3333-3333-333333333333','55555555-5555-5555-5555-555555555555','pending',   now() - interval '2 days'),
 ('33333333-3333-3333-3333-333333333333','44444444-4444-4444-4444-444444444444','rejected',  now() - interval '1 day')
on conflict (referred_id) do nothing;

create or replace function pg_temp.session(p_sub text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_sub, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub,'role','authenticated','aal','aal1')::text, true);
end $$;
create or replace function pg_temp.report(p_name text, p_ok boolean, p_detail text default '') returns void
language plpgsql as $$ begin
  raise notice '% : % %', rpad(p_name, 56), case when p_ok then 'PASS' else 'ECHEC' end, p_detail; end $$;

do $$
declare b jsonb;
begin
  perform pg_temp.session('33333333-3333-3333-3333-333333333333');
  b := public.founder_referral_board();
  perform pg_temp.report('1. lien personnel = identifiant reel', b->>'code' = 'fondateur', b->>'code');
  perform pg_temp.report('2. comptes attribues', (b->>'attributed')::int = 3, b->>'attributed');
  perform pg_temp.report('3. inscriptions confirmees (e-mail verifie)', (b->>'confirmed')::int = 2, b->>'confirmed');
  perform pg_temp.report('4. en attente / valides / refuses',
    (b->>'pending')::int = 1 and (b->>'validated')::int = 1 and (b->>'rejected')::int = 1,
    format('%s / %s / %s', b->>'pending', b->>'validated', b->>'rejected'));
end $$;

do $$
declare v record;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111');
  select * into v from public.owner_referral_overview() where founder_number = 3;
  perform pg_temp.report('5. vue globale OWNER : chiffres du fondateur',
    v.attributed = 3 and v.confirmed = 2 and v.validated = 1 and v.rejected = 1,
    format('attribues=%s confirmes=%s valides=%s', v.attributed, v.confirmed, v.validated));
end $$;

do $$
begin
  perform pg_temp.session('22222222-2222-2222-2222-222222222222');
  begin
    perform public.founder_referral_board();
    perform pg_temp.report('6. un non-fondateur n a pas de tableau', false, 'acces accorde');
  exception when others then
    perform pg_temp.report('6. un non-fondateur n a pas de tableau', sqlerrm='founder_required', sqlerrm);
  end;
  begin
    perform public.owner_referral_overview();
    perform pg_temp.report('7. vue globale refusee a un non-OWNER', false, 'acces accorde');
  exception when others then
    perform pg_temp.report('7. vue globale refusee a un non-OWNER', sqlerrm='forbidden', sqlerrm);
  end;
end $$;

do $$
declare b jsonb;
begin
  -- Un autre fondateur ne voit que ses propres (zero) lignes.
  insert into auth.users(id, email, email_confirmed_at) values
    ('66666666-6666-6666-6666-666666666666','fondateur2@example.com', now()) on conflict do nothing;
  insert into profiles(id, username) values ('66666666-6666-6666-6666-666666666666','fondateur2')
    on conflict (id) do nothing;
  insert into app_roles(user_id, role, founder_number)
    select '66666666-6666-6666-6666-666666666666','founder',4
    where not exists (select 1 from app_roles where founder_number=4);
  perform pg_temp.session('66666666-6666-6666-6666-666666666666');
  b := public.founder_referral_board();
  perform pg_temp.report('8. chaque fondateur ne voit que ses propres chiffres',
    (b->>'attributed')::int = 0 and (b->>'validated')::int = 0, b::text);
end $$;

do $$
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '{}', true);
  begin
    perform public.founder_referral_board();
    perform pg_temp.report('9. anonyme refuse', false, 'acces accorde');
  exception when others then
    perform pg_temp.report('9. anonyme refuse', sqlerrm='forbidden', sqlerrm);
  end;
end $$;

-- ---------------------------------------------------------------------------
-- Règle « inscription confirmée » : e-mail confirmé OU connexion Apple/Google
-- réellement effectuée (identité apple/google + last_sign_in_at non nul).
-- ---------------------------------------------------------------------------
insert into auth.users(id, email, email_confirmed_at, last_sign_in_at, created_at) values
 ('77777777-7777-7777-7777-777777777777','apple@example.com',  null, now(), now()),  -- Apple, session réelle
 ('88888888-8888-8888-8888-888888888888','google2@example.com',null, null,  now()),  -- identité sans session
 ('99999999-9999-9999-9999-999999999999','sansid@example.com', null, now(), now()),  -- session sans identité
 ('aaaa1111-1111-1111-1111-111111111111','github@example.com', null, now(), now())   -- autre fournisseur
on conflict do nothing;
insert into auth.identities(user_id, provider, provider_id, identity_data) values
 ('77777777-7777-7777-7777-777777777777','apple','apple-sub-1','{"email_verified":true}'::jsonb),
 ('88888888-8888-8888-8888-888888888888','google','google-sub-2','{"email_verified":true}'::jsonb),
 ('aaaa1111-1111-1111-1111-111111111111','github','github-3','{"email_verified":true}'::jsonb)
on conflict do nothing;
insert into profiles(id, username) values
 ('77777777-7777-7777-7777-777777777777','filleul4'),
 ('88888888-8888-8888-8888-888888888888','filleul5'),
 ('99999999-9999-9999-9999-999999999999','filleul6'),
 ('aaaa1111-1111-1111-1111-111111111111','filleul7')
on conflict (id) do nothing;
insert into referrals(referrer_id, referred_id, status) values
 ('33333333-3333-3333-3333-333333333333','77777777-7777-7777-7777-777777777777','pending'),
 ('33333333-3333-3333-3333-333333333333','88888888-8888-8888-8888-888888888888','pending'),
 ('33333333-3333-3333-3333-333333333333','99999999-9999-9999-9999-999999999999','pending'),
 ('33333333-3333-3333-3333-333333333333','aaaa1111-1111-1111-1111-111111111111','pending')
on conflict (referred_id) do nothing;

do $$
declare b jsonb; r record; l text;
begin
  perform pg_temp.session('33333333-3333-3333-3333-333333333333');
  b := public.founder_referral_board();
  perform pg_temp.report('10. attribues apres 4 nouvelles inscriptions',
    (b->>'attributed')::int = 7, b->>'attributed');
  perform pg_temp.report('11. confirmes = e-mail + Apple (jamais les autres)',
    (b->>'confirmed')::int = 3, b->>'confirmed');

  select string_agg(
           (u.email) || '=' || case when public.referral_signup_confirmed(u.id) then 'confirme' else 'exclu' end,
           ' | ' order by u.email)
    into l
    from auth.users u
   where u.email in ('apple@example.com','google2@example.com','sansid@example.com','github@example.com');
  perform pg_temp.report('12. regle appliquee compte par compte',
    l = 'apple@example.com=confirme | github@example.com=exclu | google2@example.com=exclu | sansid@example.com=exclu', l);

  -- La règle n'est pas appelable depuis l'application.
  begin
    perform set_config('request.jwt.claim.sub','33333333-3333-3333-3333-333333333333',true);
    if has_function_privilege('authenticated','public.referral_signup_confirmed(uuid)','EXECUTE') then
      perform pg_temp.report('13. regle non executable par un client', false, 'droit accorde a authenticated');
    else
      perform pg_temp.report('13. regle non executable par un client', true, 'execute revoque');
    end if;
  end;
end $$;
