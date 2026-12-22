-- 53 — Direct OWNER assignment of the next available founder number.
-- Replaces the hard-coded number 002 insertion. No profile/auth personal fields are
-- written. Assignment is serialized with the same lock used by founder claims.
-- Direct assignment suppresses only the founder-welcome trigger for this insert;
-- the trigger remains enabled for invitation-based founder claims.
-- Apply only after review/explicit approval for production. Rollback file is paired.
BEGIN;

-- Let the OWNER find the real existing profile by username, display name
-- (first/last-name fragments), or UUID, without changing identity fields.
CREATE OR REPLACE FUNCTION public.owner_search_users(p_query text DEFAULT '', p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid, username text, display_name text, avatar_url text, created_at timestamptz,
  is_verified boolean, is_editorial boolean, app_role text, founder_number integer,
  posts_count bigint, reports_count bigint, suspended boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE q text := btrim(coalesce(p_query, ''));
BEGIN
  PERFORM public.assert_owner();
  IF left(q, 1) = '@' THEN q := substr(q, 2); END IF;
  RETURN QUERY
  SELECT p.id, p.username, p.display_name, p.avatar_url, p.created_at, p.is_verified, p.is_editorial,
    r.role, r.founder_number,
    (SELECT count(*) FROM public.posts WHERE user_id = p.id),
    (SELECT count(*) FROM public.reports WHERE target_user_id = p.id),
    EXISTS (SELECT 1 FROM public.user_suspensions s WHERE s.user_id = p.id AND s.lifted_at IS NULL)
  FROM public.profiles p
  LEFT JOIN public.app_roles r ON r.user_id = p.id
  WHERE q = ''
     OR coalesce(p.username, '') ILIKE '%' || q || '%'
     OR coalesce(p.display_name, '') ILIKE '%' || q || '%'
     OR p.id::text ILIKE '%' || q || '%'
  ORDER BY p.created_at DESC
  LIMIT 30 OFFSET greatest(0, coalesce(p_offset, 0));
END;
$$;

-- The confirmed production RPC returns void. Drop/recreate is required to change
-- its return type to integer so the client can show the number actually allocated.
DROP FUNCTION IF EXISTS public.assign_personal_founder(uuid);

CREATE FUNCTION public.assign_personal_founder(p_user uuid) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  n integer;
  previous_suppression text;
BEGIN
  PERFORM public.assert_owner();

  IF p_user IS NULL THEN
    RAISE EXCEPTION 'invalid_target' USING ERRCODE = '22023';
  END IF;

  -- Serialize all founder-number allocation paths. The unique constraint remains
  -- the final integrity guard against any writer that does not use this lock.
  PERFORM pg_advisory_xact_lock(100100);

  IF NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = p_user) THEN
    RAISE EXCEPTION 'user_not_found' USING ERRCODE = 'P0002';
  END IF;

  -- Only an actual, non-editorial member profile may receive a founder role.
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = p_user AND coalesce(p.is_editorial, false) = false
  ) THEN
    RAISE EXCEPTION 'profile_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF EXISTS (SELECT 1 FROM public.app_roles r WHERE r.user_id = p_user) THEN
    RAISE EXCEPTION 'already_founder' USING ERRCODE = 'P0001';
  END IF;

  SELECT candidate
    INTO n
    FROM generate_series(2, 100) AS gs(candidate)
   WHERE NOT EXISTS (
     SELECT 1 FROM public.app_roles r WHERE r.founder_number = gs.candidate
   )
   ORDER BY gs.candidate
   LIMIT 1;

  IF n IS NULL THEN
    RAISE EXCEPTION 'founders_full' USING ERRCODE = 'P0001';
  END IF;

  -- Scope suppression to this transaction and restore the previous value
  -- immediately after the insert. The existing trigger remains active for all
  -- other founder grants (including invitation claims).
  previous_suppression := current_setting('nova.suppress_founder_welcome', true);
  PERFORM set_config('nova.suppress_founder_welcome', 'on', true);

  INSERT INTO public.app_roles(user_id, role, founder_number)
  VALUES (p_user, 'founder', n);

  PERFORM set_config('nova.suppress_founder_welcome', coalesce(previous_suppression, ''), true);
  RETURN n;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_founder_welcome() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF NEW.role = 'founder'
     AND current_setting('nova.suppress_founder_welcome', true) IS DISTINCT FROM 'on' THEN
    INSERT INTO public.notifications (user_id, actor_id, kind, body)
    VALUES (NEW.user_id, NULL, 'founder_welcome',
      'Votre invitation exclusive est arrivée ! Vous faites désormais partie des 100 membres fondateurs de NovaMeet. Une nouvelle aventure commence.');
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.assign_personal_founder(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_personal_founder(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.owner_search_users(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_search_users(text, integer) TO authenticated;
REVOKE ALL ON FUNCTION public.notify_founder_welcome() FROM PUBLIC, anon, authenticated;

-- Migration guard: required owner check, UUID target, atomic allocator, no profile
-- update, cap, and no old hard-coded value in the deployed routine body.
DO $verify$
DECLARE
  body text;
BEGIN
  SELECT lower(p.prosrc) INTO body
  FROM pg_proc p
  WHERE p.oid = 'public.assign_personal_founder(uuid)'::regprocedure;

  IF body IS NULL
     OR body NOT LIKE '%public.assert_owner()%'
     OR body NOT LIKE '%pg_advisory_xact_lock(100100)%'
     OR body NOT LIKE '%generate_series(2, 100)%'
     OR body NOT LIKE '%founders_full%'
     OR body LIKE '%values (p_user, ''founder'', 2)%'
     OR body LIKE '%update public.profiles%' THEN
    RAISE EXCEPTION '53 verification failed: direct founder allocator body is not as expected';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid = 'public.app_roles'::regclass
      AND c.conname = 'app_roles_founder_number_key'
      AND c.contype = 'u'
  ) THEN
    RAISE EXCEPTION '53 verification failed: founder_number unique constraint is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'app_roles'
      AND t.tgname = 'app_roles_founder_welcome' AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION '53 verification failed: expected app_roles_founder_welcome trigger is missing';
  END IF;
END;
$verify$;

NOTIFY pgrst, 'reload schema';
COMMIT;
