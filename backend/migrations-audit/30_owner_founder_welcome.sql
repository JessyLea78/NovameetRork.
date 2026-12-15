-- 30: one-time founder welcome for the existing OWNER (n°001), who held the role
-- before the app_roles_founder_welcome trigger existed. Idempotent: inserts only
-- when no founder_welcome notification exists for that user.
-- Rollback: DELETE FROM public.notifications WHERE kind = 'founder_welcome'
--           AND user_id IN (SELECT user_id FROM public.app_roles WHERE role = 'owner');
BEGIN;
INSERT INTO public.notifications (user_id, actor_id, kind, body)
SELECT r.user_id, NULL, 'founder_welcome',
  'Votre invitation exclusive est arrivée ! Vous faites désormais partie des 100 membres fondateurs de NovaMeet. Une nouvelle aventure commence.'
FROM public.app_roles r
WHERE r.role = 'owner'
  AND NOT EXISTS (SELECT 1 FROM public.notifications n
                  WHERE n.user_id = r.user_id AND n.kind = 'founder_welcome');
COMMIT;
