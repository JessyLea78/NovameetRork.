-- Reconstitution de l'état AVANT la migration 45 (réplique de la prod actuelle).
create or replace function public.assert_owner() returns void
language plpgsql stable security definer set search_path to 'public' as $$
BEGIN
  IF auth.uid() IS NULL OR NOT is_owner(auth.uid()) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' THEN RAISE EXCEPTION 'mfa_required' USING ERRCODE = '42501'; END IF;
END $$;

create or replace function public.claim_owner() returns jsonb
language plpgsql security definer set search_path to 'public' as $$
DECLARE u auth.users%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT * INTO u FROM auth.users WHERE id = auth.uid();
  IF lower(u.email) <> 'novameet.contact@gmail.com' OR u.email_confirmed_at IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' THEN RAISE EXCEPTION 'mfa_required' USING ERRCODE = '42501'; END IF;
  PERFORM pg_advisory_xact_lock(100100);
  IF EXISTS (SELECT 1 FROM app_roles WHERE role = 'owner' AND user_id <> u.id) THEN
    RAISE EXCEPTION 'owner_already_bound' USING ERRCODE = '42501'; END IF;
  INSERT INTO app_roles(user_id, role, founder_number) VALUES (u.id, 'owner', 1) ON CONFLICT (user_id) DO NOTHING;
  RETURN jsonb_build_object('role','owner','founder_number',1);
END $$;

create or replace function public.acting_uid() returns uuid
language plpgsql stable security definer set search_path to 'public' as $$
declare h text; a uuid; me uuid := auth.uid();
begin
  if me is null then return null; end if;
  begin h := current_setting('request.headers', true)::json ->> 'x-nova-acting-as'; exception when others then h := null; end;
  if h is null or h = '' then return me; end if;
  begin a := h::uuid; exception when others then raise exception 'acting_forbidden' using errcode = '42501'; end;
  if a = me then return me; end if;
  if coalesce(auth.jwt()->>'aal','') = 'aal2'
     and exists (select 1 from app_roles where user_id = me and role = 'owner')
     and exists (select 1 from profiles where id = a and is_editorial and managed_by = me) then
    return a;
  end if;
  raise exception 'acting_forbidden' using errcode = '42501';
end $$;

create or replace function public.request_certification(p_adult boolean)
returns public.certification_requests
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r public.certification_requests; aal text := coalesce(auth.jwt() ->> 'aal','aal1');
begin
  if me is null then raise exception 'not authenticated'; end if;
  if not coalesce((select enabled from feature_flags where key='certification_intake'), false) then
    raise exception 'certification_not_enabled' using errcode='42501';
  end if;
  if not coalesce(p_adult,false) then raise exception 'adult_required'; end if;
  if aal <> 'aal2' then raise exception 'mfa_required' using errcode='42501'; end if;
  if not exists (select 1 from auth.users where id=me and email_confirmed_at is not null) then
    raise exception 'email_not_confirmed' using errcode='42501';
  end if;
  if coalesce((select is_editorial from profiles where id=me), true) then
    raise exception 'editorial_cannot_certify' using errcode='42501';
  end if;
  insert into certification_requests(user_id, status, adult_confirmed) values (me,'pending',true) returning * into r;
  return r;
end $$;

drop policy if exists "ed profiles owner write" on public.editorial_profiles;
create policy "ed profiles owner write" on public.editorial_profiles for all to authenticated
  using (public.is_owner() and coalesce(auth.jwt()->>'aal','')='aal2')
  with check (public.is_owner() and coalesce(auth.jwt()->>'aal','')='aal2');
drop policy if exists "ed posts owner write" on public.editorial_posts;
create policy "ed posts owner write" on public.editorial_posts for all to authenticated
  using (public.is_owner() and coalesce(auth.jwt()->>'aal','')='aal2')
  with check (public.is_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

grant execute on function public.assert_owner() to authenticated;
grant execute on function public.claim_owner() to authenticated;
grant execute on function public.acting_uid() to authenticated;
grant execute on function public.request_certification(boolean) to authenticated;
grant select, insert, update, delete on editorial_profiles, editorial_posts to authenticated;
