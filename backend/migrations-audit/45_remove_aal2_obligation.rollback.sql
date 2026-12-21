-- Rollback de la migration 45 : réinstalle l'obligation d'AAL2.
-- Les 6 définitions sont recopiées VERBATIM des migrations 16, 17 et 34 :
-- après exécution, l'état est identique à l'octet à celui d'avant la migration 45.
begin;

CREATE OR REPLACE FUNCTION public.assert_owner() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT is_owner(auth.uid()) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' THEN RAISE EXCEPTION 'mfa_required' USING ERRCODE = '42501'; END IF;
END $$;

CREATE OR REPLACE FUNCTION public.claim_owner() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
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

CREATE OR REPLACE FUNCTION public.acting_uid() RETURNS uuid
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE h text; a uuid; me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN RETURN NULL; END IF;
  BEGIN h := current_setting('request.headers', true)::json ->> 'x-nova-acting-as'; EXCEPTION WHEN others THEN h := NULL; END;
  IF h IS NULL OR h = '' THEN RETURN me; END IF;
  BEGIN a := h::uuid; EXCEPTION WHEN others THEN RAISE EXCEPTION 'acting_forbidden' USING ERRCODE = '42501'; END;
  IF a = me THEN RETURN me; END IF;
  IF coalesce(auth.jwt() ->> 'aal','') = 'aal2'
     AND EXISTS (SELECT 1 FROM app_roles WHERE user_id = me AND role = 'owner')
     AND EXISTS (SELECT 1 FROM profiles WHERE id = a AND is_editorial AND managed_by = me) THEN
    RETURN a;
  END IF;
  RAISE EXCEPTION 'acting_forbidden' USING ERRCODE = '42501';
END $$;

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
  if coalesce((select is_verified from profiles where id=me), false) then raise exception 'already_verified'; end if;
  if exists (select 1 from certification_requests where user_id=me and status='pending') then
    raise exception 'request_already_pending';
  end if;
  if (select count(*) from certification_requests where user_id=me and created_at > now() - interval '30 days') >= 3 then
    raise exception 'too_many_requests';
  end if;
  insert into certification_requests(user_id, status, adult_confirmed) values (me,'pending',true) returning * into r;
  return r;
end $$;

DROP POLICY IF EXISTS "ed profiles owner write" ON public.editorial_profiles;
CREATE POLICY "ed profiles owner write" ON public.editorial_profiles FOR ALL TO authenticated
  USING (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2') WITH CHECK (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2');

DROP POLICY IF EXISTS "ed posts owner write" ON public.editorial_posts;
CREATE POLICY "ed posts owner write" ON public.editorial_posts FOR ALL TO authenticated
  USING (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2') WITH CHECK (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2');
GRANT EXECUTE ON FUNCTION public.acting_uid() TO authenticated;
REVOKE ALL ON FUNCTION public.request_certification(boolean) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.request_certification(boolean) TO authenticated;

commit;
