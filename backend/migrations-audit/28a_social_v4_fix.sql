-- 2026-12-15 — Social V4 fix: infinite RLS recursion posts <-> post_collaborators
-- (policies referencing each other's tables). Helpers SECURITY DEFINER bypass RLS.
-- Rollback: restore policies from 28_social_v4.sql and drop helpers.
BEGIN;
CREATE OR REPLACE FUNCTION public.is_post_author(p_post uuid, p_user uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM public.posts WHERE id = p_post AND user_id = p_user);
$$;
CREATE OR REPLACE FUNCTION public.is_accepted_collaborator(p_post uuid, p_user uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM public.post_collaborators WHERE post_id = p_post AND user_id = p_user AND status = 'accepted');
$$;
REVOKE ALL ON FUNCTION public.is_post_author(uuid,uuid), public.is_accepted_collaborator(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_post_author(uuid,uuid), public.is_accepted_collaborator(uuid,uuid) TO authenticated;

DROP POLICY IF EXISTS "collab readable parties" ON public.post_collaborators;
CREATE POLICY "collab readable parties" ON public.post_collaborators FOR SELECT TO authenticated
  USING (user_id = (SELECT public.acting_uid()) OR public.is_post_author(post_id, (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "collab insert author" ON public.post_collaborators;
CREATE POLICY "collab insert author" ON public.post_collaborators FOR INSERT TO authenticated
  WITH CHECK (invited_by = (SELECT public.acting_uid()) AND status = 'pending'
    AND public.is_post_author(post_id, (SELECT public.acting_uid()))
    AND NOT public.is_blocked_between((SELECT public.acting_uid()), user_id));
DROP POLICY IF EXISTS "collab delete author" ON public.post_collaborators;
CREATE POLICY "collab delete author" ON public.post_collaborators FOR DELETE TO authenticated
  USING (public.is_post_author(post_id, (SELECT public.acting_uid())));

DROP POLICY IF EXISTS "posts readable accepted collaborator" ON public.posts;
CREATE POLICY "posts readable accepted collaborator" ON public.posts FOR SELECT TO authenticated
  USING (public.is_accepted_collaborator(id, (SELECT public.acting_uid())));

DROP POLICY IF EXISTS "post media readable visible" ON public.post_media;
CREATE POLICY "post media readable visible" ON public.post_media FOR SELECT TO authenticated
  USING (public.is_accepted_collaborator(post_id, (SELECT public.acting_uid()))
    OR EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND public.can_view_content(p.user_id, p.visibility)));
DROP POLICY IF EXISTS "post media write author" ON public.post_media;
CREATE POLICY "post media write author" ON public.post_media TO authenticated
  USING (public.is_post_author(post_id, (SELECT public.acting_uid())))
  WITH CHECK (public.is_post_author(post_id, (SELECT public.acting_uid())));
COMMIT;
