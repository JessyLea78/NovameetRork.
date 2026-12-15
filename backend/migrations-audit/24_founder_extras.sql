-- 2026-12-15 — NovaMeet: founder welcome notification (in-app) + real founders_count.
-- Additive and reversible. The trigger fires once per app_roles row (PK user_id),
-- i.e. exactly once when claim_founder / assign_personal_founder grants the role.
-- Rollback: DROP TRIGGER IF EXISTS app_roles_founder_welcome ON public.app_roles;
--           DROP FUNCTION IF EXISTS public.notify_founder_welcome();
--           (founders_count() then keeps the value below; restore the migration-16 body to revert fully.)
BEGIN;

-- Allow the new kind (all previous kinds kept verbatim).
ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_kind_check;
ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check
  CHECK (kind = ANY (ARRAY['follow','like','comment','mention','message','story','live','invite','call','world','match','founder_welcome']));

CREATE OR REPLACE FUNCTION public.notify_founder_welcome() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF NEW.role = 'founder' THEN
    INSERT INTO public.notifications (user_id, actor_id, kind, body)
    VALUES (NEW.user_id, NULL, 'founder_welcome',
      'Votre invitation exclusive est arrivée ! Vous faites désormais partie des 100 membres fondateurs de NovaMeet. Une nouvelle aventure commence.');
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS app_roles_founder_welcome ON public.app_roles;
CREATE TRIGGER app_roles_founder_welcome
  AFTER INSERT ON public.app_roles
  FOR EACH ROW EXECUTE FUNCTION public.notify_founder_welcome();
REVOKE ALL ON FUNCTION public.notify_founder_welcome() FROM PUBLIC, anon, authenticated;

-- Real total of founders (migration 16 returned 1 for a non-owner founder caller).
CREATE OR REPLACE FUNCTION public.founders_count() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT count(*)::int FROM app_roles
$$;
REVOKE ALL ON FUNCTION public.founders_count() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.founders_count() TO authenticated;

COMMIT;

-- ROLLBACK (manual):
-- DROP TRIGGER IF EXISTS app_roles_founder_welcome ON public.app_roles;
-- DROP FUNCTION IF EXISTS public.notify_founder_welcome();
-- CREATE OR REPLACE FUNCTION public.founders_count() RETURNS integer LANGUAGE sql STABLE
--   SECURITY DEFINER SET search_path TO 'public' AS $$
--   SELECT count(*)::int FROM app_roles WHERE user_id = auth.uid() OR public.is_owner() $$;
