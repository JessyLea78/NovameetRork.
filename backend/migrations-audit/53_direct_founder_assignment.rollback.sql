-- Manual rollback for 53_direct_founder_assignment.sql.
-- Restores the previous fixed-number RPC and the original unconditional welcome
-- notification trigger behavior. This intentionally restores the known defect.
BEGIN;

CREATE OR REPLACE FUNCTION public.owner_search_users(p_query text DEFAULT '', p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid, username text, display_name text, avatar_url text, created_at timestamptz,
  is_verified boolean, is_editorial boolean, app_role text, founder_number integer,
  posts_count bigint, reports_count bigint, suspended boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  PERFORM public.assert_owner();
  RETURN QUERY
  SELECT p.id, p.username, p.display_name, p.avatar_url, p.created_at, p.is_verified, p.is_editorial,
    r.role, r.founder_number,
    (SELECT count(*) FROM public.posts WHERE user_id = p.id),
    (SELECT count(*) FROM public.reports WHERE target_user_id = p.id),
    EXISTS (SELECT 1 FROM public.user_suspensions s WHERE s.user_id = p.id AND s.lifted_at IS NULL)
  FROM public.profiles p
  LEFT JOIN public.app_roles r ON r.user_id = p.id
  WHERE coalesce(p_query, '') = '' OR p.username ILIKE '%' || p_query || '%'
  ORDER BY p.created_at DESC
  LIMIT 30 OFFSET greatest(0, coalesce(p_offset, 0));
END;
$$;

DROP FUNCTION IF EXISTS public.assign_personal_founder(uuid);

CREATE FUNCTION public.assign_personal_founder(p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  PERFORM public.assert_owner();
  PERFORM pg_advisory_xact_lock(100100);
  INSERT INTO public.app_roles(user_id, role, founder_number)
  VALUES (p_user, 'founder', 2);
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_founder_welcome() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF NEW.role = 'founder' THEN
    INSERT INTO public.notifications (user_id, actor_id, kind, body)
    VALUES (NEW.user_id, NULL, 'founder_welcome',
      'Votre invitation exclusive est arrivée ! Vous faites désormais partie des 100 membres fondateurs de NovaMeet. Une nouvelle aventure commence.');
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.assign_personal_founder(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_personal_founder(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.notify_founder_welcome() FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
