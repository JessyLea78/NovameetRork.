-- 53 — Attribution directe du prochain numéro fondateur disponible.
-- Correctif appliqué sur le projet Supabase de production le 2026-12-22.
-- Remplace l'ancien INSERT codé en dur sur founder_number = 2.
-- Conserve OWNER #001, le numéro #002 déjà attribué, le plafond #100,
-- l'ACL existante (authenticated uniquement) et le verrou transactionnel partagé.
-- L'insertion déclenche le trigger founder_welcome existant, sans invitation/code.

CREATE OR REPLACE FUNCTION public.assign_personal_founder(p_user uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  next_number integer;
BEGIN
  PERFORM public.assert_owner();

  IF p_user IS NULL THEN
    RAISE EXCEPTION 'profile_required';
  END IF;

  PERFORM pg_advisory_xact_lock(100100);

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user)
     OR NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user) THEN
    RAISE EXCEPTION 'profile_not_found';
  END IF;

  IF EXISTS (SELECT 1 FROM public.app_roles WHERE user_id = p_user) THEN
    RAISE EXCEPTION 'already_member';
  END IF;

  SELECT min(n)
    INTO next_number
    FROM generate_series(3, 100) AS n
   WHERE NOT EXISTS (
     SELECT 1 FROM public.app_roles r WHERE r.founder_number = n
   );

  IF next_number IS NULL THEN
    RAISE EXCEPTION 'founders_full';
  END IF;

  INSERT INTO public.app_roles(user_id, role, founder_number)
  VALUES (p_user, 'founder', next_number);
END;
$function$;

-- Read-only verification after deployment:
-- SELECT pg_get_functiondef('public.assign_personal_founder(uuid)'::regprocedure);
-- SELECT has_function_privilege('anon','public.assign_personal_founder(uuid)','execute') AS anon_can_execute,
--        has_function_privilege('authenticated','public.assign_personal_founder(uuid)','execute') AS authenticated_can_execute;
