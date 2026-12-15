-- 2026-11-08 audit fix #2: content visibility.
-- "Amis" now means mutual follow (a stranger could previously follow someone and instantly read
-- their friends-only content). Private accounts show everything to friends only. Blocks hide
-- content both ways. Expired stories are only visible to their author. Comments/likes inherit
-- the visibility of their post. Old policy definitions are saved in backend/backups/2026-11-08/policies.json.

CREATE OR REPLACE FUNCTION public.is_blocked_between(a uuid, b uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = a AND blocked_id = b) OR (blocker_id = b AND blocked_id = a));
$$;

CREATE OR REPLACE FUNCTION public.are_friends(a uuid, b uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM follows WHERE follower_id = a AND following_id = b)
     AND EXISTS (SELECT 1 FROM follows WHERE follower_id = b AND following_id = a);
$$;

CREATE OR REPLACE FUNCTION public.can_view_content(owner uuid, vis text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT CASE
    WHEN auth.uid() IS NULL THEN false
    WHEN owner = auth.uid() THEN true
    WHEN public.is_blocked_between(owner, auth.uid()) THEN false
    WHEN vis = 'public' AND NOT coalesce((SELECT is_private FROM profiles WHERE id = owner), false) THEN true
    ELSE public.are_friends(owner, auth.uid())
  END;
$$;

REVOKE EXECUTE ON FUNCTION public.is_blocked_between(uuid, uuid), public.are_friends(uuid, uuid),
  public.can_view_content(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_blocked_between(uuid, uuid), public.are_friends(uuid, uuid),
  public.can_view_content(uuid, text) TO authenticated, service_role;

-- posts
DROP POLICY IF EXISTS "posts readable" ON public.posts;
CREATE POLICY "posts readable" ON public.posts FOR SELECT TO authenticated
  USING (public.can_view_content(user_id, visibility));
DROP POLICY IF EXISTS "posts insert own" ON public.posts;
CREATE POLICY "posts insert own" ON public.posts FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

-- stories
DROP POLICY IF EXISTS "stories readable" ON public.stories;
CREATE POLICY "stories readable" ON public.stories FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR (expires_at > now() AND public.can_view_content(user_id, visibility)));

-- comments: readable when the post is visible and nobody in the pair blocked the other
DROP POLICY IF EXISTS "comments readable" ON public.comments;
CREATE POLICY "comments readable" ON public.comments FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM posts p WHERE p.id = comments.post_id)
         AND NOT public.is_blocked_between(user_id, auth.uid()));
DROP POLICY IF EXISTS "comments insert own" ON public.comments;
CREATE POLICY "comments insert own" ON public.comments FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND EXISTS (SELECT 1 FROM posts p WHERE p.id = comments.post_id));
DROP POLICY IF EXISTS "comments delete own" ON public.comments;
CREATE POLICY "comments delete own" ON public.comments FOR DELETE TO authenticated
  USING (auth.uid() = user_id OR EXISTS (SELECT 1 FROM posts p WHERE p.id = comments.post_id AND p.user_id = auth.uid()));

-- likes / saves: only on visible posts
DROP POLICY IF EXISTS "likes readable" ON public.likes;
CREATE POLICY "likes readable" ON public.likes FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR EXISTS (SELECT 1 FROM posts p WHERE p.id = likes.post_id));
DROP POLICY IF EXISTS "likes insert own" ON public.likes;
CREATE POLICY "likes insert own" ON public.likes FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND EXISTS (SELECT 1 FROM posts p WHERE p.id = likes.post_id));
DROP POLICY IF EXISTS "saves insert own" ON public.saves;
CREATE POLICY "saves insert own" ON public.saves FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND EXISTS (SELECT 1 FROM posts p WHERE p.id = saves.post_id));

-- story reactions: only on stories you can see
DROP POLICY IF EXISTS "story reactions upsert own" ON public.story_reactions;
CREATE POLICY "story reactions upsert own" ON public.story_reactions FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND EXISTS (SELECT 1 FROM stories s WHERE s.id = story_reactions.story_id));

-- follows: impossible to follow someone you blocked or who blocked you
DROP POLICY IF EXISTS "follows insert own" ON public.follows;
CREATE POLICY "follows insert own" ON public.follows FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = follower_id AND NOT public.is_blocked_between(follower_id, following_id));
DROP POLICY IF EXISTS "follows readable" ON public.follows;
CREATE POLICY "follows readable" ON public.follows FOR SELECT TO authenticated USING (true);
-- a user can also remove someone who follows them (used when blocking)
DROP POLICY IF EXISTS "follows delete own" ON public.follows;
CREATE POLICY "follows delete own" ON public.follows FOR DELETE TO authenticated
  USING (auth.uid() = follower_id OR auth.uid() = following_id);

DROP POLICY IF EXISTS "blocks own insert" ON public.blocks;
CREATE POLICY "blocks own insert" ON public.blocks FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = blocker_id AND blocker_id <> blocked_id);

-- profiles: signed-in users only (was readable with the public key alone)
DROP POLICY IF EXISTS "profiles readable" ON public.profiles;
CREATE POLICY "profiles readable" ON public.profiles FOR SELECT TO authenticated USING (true);

-- reports: bounded reason, cannot report yourself
DROP POLICY IF EXISTS "reports insert own" ON public.reports;
CREATE POLICY "reports insert own" ON public.reports FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = reporter_id AND char_length(reason) BETWEEN 1 AND 500
              AND (target_user_id IS NULL OR target_user_id <> auth.uid())
              AND (target_user_id IS NOT NULL OR target_post_id IS NOT NULL));

-- views only count on posts the caller can see; no anonymous calls
CREATE OR REPLACE FUNCTION public.record_post_view(target uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  UPDATE posts SET view_count = view_count + 1
  WHERE id = target AND auth.uid() IS NOT NULL AND public.can_view_content(user_id, visibility);
$$;
REVOKE EXECUTE ON FUNCTION public.record_post_view(uuid), public.get_or_create_direct_conversation(uuid),
  public.is_conversation_member(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_post_view(uuid), public.get_or_create_direct_conversation(uuid),
  public.is_conversation_member(uuid) TO authenticated, service_role;

-- no notifications between blocked users
CREATE OR REPLACE FUNCTION public.notify_social()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE owner uuid;
BEGIN
  IF TG_TABLE_NAME = 'follows' THEN
    IF public.is_blocked_between(new.following_id, new.follower_id) THEN RETURN NULL; END IF;
    INSERT INTO notifications (user_id, actor_id, kind, body)
    SELECT new.following_id, new.follower_id, 'follow', 'a commencé à vous suivre'
    FROM private_profiles p WHERE p.id = new.following_id AND p.notify_follows;
  ELSIF TG_TABLE_NAME = 'likes' THEN
    SELECT user_id INTO owner FROM posts WHERE id = new.post_id;
    IF owner IS NOT NULL AND owner <> new.user_id AND NOT public.is_blocked_between(owner, new.user_id) THEN
      INSERT INTO notifications (user_id, actor_id, kind, post_id, body)
      SELECT owner, new.user_id, 'like', new.post_id, 'a aimé votre publication'
      FROM private_profiles p WHERE p.id = owner AND p.notify_likes;
    END IF;
  ELSIF TG_TABLE_NAME = 'comments' THEN
    SELECT user_id INTO owner FROM posts WHERE id = new.post_id;
    IF owner IS NOT NULL AND owner <> new.user_id AND NOT public.is_blocked_between(owner, new.user_id) THEN
      INSERT INTO notifications (user_id, actor_id, kind, post_id, body)
      SELECT owner, new.user_id, 'comment', new.post_id, left(new.body, 120)
      FROM private_profiles p WHERE p.id = owner AND p.notify_comments;
    END IF;
  END IF;
  RETURN NULL;
END;
$$;

CREATE INDEX IF NOT EXISTS blocks_blocked_idx ON public.blocks (blocked_id);
CREATE INDEX IF NOT EXISTS stories_user_idx ON public.stories (user_id, expires_at);
CREATE INDEX IF NOT EXISTS notifications_unread_idx ON public.notifications (user_id) WHERE NOT read;
