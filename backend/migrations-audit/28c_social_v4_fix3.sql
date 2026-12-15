-- 2026-12-15 — Social V4 fix 3: infinite RLS recursion channels <-> channel_members <-> channel_posts.
-- Rollback: restore policies from 28_social_v4.sql, drop helpers.
BEGIN;
CREATE OR REPLACE FUNCTION public.is_channel_member(p_channel uuid, p_user uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM public.channel_members WHERE channel_id = p_channel AND user_id = p_user);
$$;
CREATE OR REPLACE FUNCTION public.channel_owner_of(p_channel uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT owner_id FROM public.channels WHERE id = p_channel;
$$;
CREATE OR REPLACE FUNCTION public.is_channel_admin_or_owner(p_channel uuid, p_user uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM public.channels c WHERE c.id = p_channel AND c.owner_id = p_user)
      OR EXISTS (SELECT 1 FROM public.channel_members m WHERE m.channel_id = p_channel AND m.user_id = p_user AND m.role = 'admin');
$$;
REVOKE ALL ON FUNCTION public.is_channel_member(uuid,uuid), public.channel_owner_of(uuid), public.is_channel_admin_or_owner(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_channel_member(uuid,uuid), public.channel_owner_of(uuid), public.is_channel_admin_or_owner(uuid,uuid) TO authenticated;

DROP POLICY IF EXISTS "channels readable member" ON public.channels;
CREATE POLICY "channels readable member" ON public.channels FOR SELECT TO authenticated
  USING (public.is_channel_member(id, (SELECT public.acting_uid())) AND NOT public.is_blocked_between(owner_id, (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "channel members readable" ON public.channel_members;
CREATE POLICY "channel members readable" ON public.channel_members FOR SELECT TO authenticated
  USING (public.is_channel_member(channel_id, (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "channel members insert owner admin" ON public.channel_members;
CREATE POLICY "channel members insert owner admin" ON public.channel_members FOR INSERT TO authenticated
  WITH CHECK (public.is_channel_admin_or_owner(channel_id, (SELECT public.acting_uid()))
    AND NOT public.is_blocked_between((SELECT public.acting_uid()), user_id));
DROP POLICY IF EXISTS "channel posts readable member" ON public.channel_posts;
CREATE POLICY "channel posts readable member" ON public.channel_posts FOR SELECT TO authenticated
  USING (public.is_channel_member(channel_id, (SELECT public.acting_uid()))
    AND NOT public.is_blocked_between(public.channel_owner_of(channel_id), (SELECT public.acting_uid()))
    AND NOT public.is_blocked_between(author_id, (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "channel posts publish owner admin" ON public.channel_posts;
CREATE POLICY "channel posts publish owner admin" ON public.channel_posts FOR INSERT TO authenticated
  WITH CHECK (author_id = (SELECT public.acting_uid()) AND public.is_channel_admin_or_owner(channel_id, (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "channel posts delete author owner" ON public.channel_posts;
CREATE POLICY "channel posts delete author owner" ON public.channel_posts FOR DELETE TO authenticated
  USING (author_id = (SELECT public.acting_uid()) OR public.channel_owner_of(channel_id) = (SELECT public.acting_uid()));
COMMIT;
