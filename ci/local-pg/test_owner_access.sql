-- Tests réels du contrôle d'accès OWNER (aucune donnée de production : base locale répliquée).
\set ON_ERROR_STOP off
insert into auth.users(id, email, email_confirmed_at) values
  ('11111111-1111-1111-1111-111111111111','novameet.contact@gmail.com', now()),
  ('22222222-2222-2222-2222-222222222222','membre@example.com', now()),
  ('33333333-3333-3333-3333-333333333333','editorial@example.com', now())
on conflict do nothing;
insert into app_roles(user_id, role, founder_number)
  select '11111111-1111-1111-1111-111111111111','owner',1 where not exists (select 1 from app_roles where role='owner');
insert into profiles(id, is_editorial, managed_by) values
  ('22222222-2222-2222-2222-222222222222', false, null),
  ('33333333-3333-3333-3333-333333333333', true, '11111111-1111-1111-1111-111111111111')
on conflict do nothing;
insert into feature_flags(key, enabled) values ('certification_intake', true) on conflict (key) do update set enabled = true;

create or replace function pg_temp.session(p_sub text, p_aal text) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_sub, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role','authenticated','aal', p_aal)::text, true);
end $$;

create or replace function pg_temp.report(p_name text, p_ok boolean, p_detail text default '') returns void
language plpgsql as $$
begin
  raise notice '% : % %', rpad(p_name, 62), case when p_ok then 'PASS' else 'ECHEC' end, p_detail;
end $$;

-- 1. OWNER en aal1 (aucune 2FA) : assert_owner doit passer
do $$
declare ok boolean := false; msg text := '';
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111','aal1');
  begin
    perform public.assert_owner();
    ok := true;
  exception when others then msg := sqlerrm;
  end;
  perform pg_temp.report('OWNER sans 2FA (aal1) -> assert_owner autorise', ok, msg);
end $$;

-- 2. OWNER en aal2 : toujours autorisé
do $$
declare ok boolean := false; msg text := '';
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111','aal2');
  begin perform public.assert_owner(); ok := true; exception when others then msg := sqlerrm; end;
  perform pg_temp.report('OWNER avec 2FA (aal2) -> autorise', ok, msg);
end $$;

-- 3. Membre ordinaire en aal1 : refusé
do $$
declare ok boolean := false;
begin
  perform pg_temp.session('22222222-2222-2222-2222-222222222222','aal1');
  begin perform public.assert_owner(); exception when others then ok := (sqlstate = '42501'); end;
  perform pg_temp.report('Membre (non OWNER) -> refuse 42501', ok);
end $$;

-- 4. Membre ordinaire en aal2 : refusé quand même (le rôle est la seule clé)
do $$
declare ok boolean := false;
begin
  perform pg_temp.session('22222222-2222-2222-2222-222222222222','aal2');
  begin perform public.assert_owner(); exception when others then ok := (sqlstate = '42501'); end;
  perform pg_temp.report('Membre avec 2FA -> refuse quand meme', ok);
end $$;

-- 5. Anonyme : refusé
do $$
declare ok boolean := false;
begin
  perform set_config('request.jwt.claim.sub','',true);
  perform set_config('request.jwt.claims','{}',true);
  begin perform public.assert_owner(); exception when others then ok := (sqlstate = '42501'); end;
  perform pg_temp.report('Anonyme -> refuse 42501', ok);
end $$;

-- 6. Certification : plus de mfa_required pour un membre en aal1
do $$
declare err text := '';
begin
  perform pg_temp.session('22222222-2222-2222-2222-222222222222','aal1');
  begin perform public.request_certification(true); exception when others then err := sqlerrm; end;
  perform pg_temp.report('Certification en aal1 : pas de mfa_required', err not ilike '%mfa%', err);
end $$;

-- 7. acting_uid (profil editorial gere) en aal1
do $$
declare got uuid;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111','aal1');
  perform set_config('request.headers', jsonb_build_object('x-nova-acting-as','33333333-3333-3333-3333-333333333333')::text, true);
  got := public.acting_uid();
  perform pg_temp.report('acting_uid OWNER en aal1 sur profil gere', got = '33333333-3333-3333-3333-333333333333', coalesce(got::text,'null'));
end $$;

-- 8. RLS : OWNER en aal1 peut ecrire les tables editorial ; un membre ne peut pas
do $$
declare owner_ok boolean := false; member_blocked boolean := false;
begin
  perform pg_temp.session('11111111-1111-1111-1111-111111111111','aal1');
  execute 'set local role authenticated';
  begin insert into editorial_profiles(handle) values ('test-owner'); owner_ok := true; exception when others then owner_ok := false; end;
  execute 'reset role';
  perform pg_temp.session('22222222-2222-2222-2222-222222222222','aal1');
  execute 'set local role authenticated';
  begin insert into editorial_profiles(handle) values ('test-member'); exception when others then member_blocked := true; end;
  execute 'reset role';
  perform pg_temp.report('RLS editorial : OWNER aal1 autorise / membre bloque', owner_ok and member_blocked,
    format('owner=%s membre_bloque=%s', owner_ok, member_blocked));
end $$;

-- 9. Aucune fonction ni politique ne mentionne plus aal
do $$
declare n int;
begin
  select count(*) into n from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname in ('assert_owner','claim_owner','acting_uid','request_certification')
     and p.prosrc ilike '%aal%';
  perform pg_temp.report('Aucune fonction OWNER ne mentionne aal', n = 0, n::text);
  select count(*) into n from pg_policies where schemaname='public' and coalesce(qual,'')||coalesce(with_check,'') ilike '%aal%';
  perform pg_temp.report('Aucune politique RLS ne mentionne aal', n = 0, n::text);
end $$;
