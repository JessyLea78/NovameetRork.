-- 2026-11-23 — NovaMeet Premium 2026 (additive, reversible; no existing row is modified or deleted).
-- 1. 'private' post audience (only the author) + profile display option + media framing.
-- 2. Comments: one-level replies, likes, edit, report target, realtime.
-- 3. Shared posts inside conversations (RLS on the post still decides who can open it).
-- 4. Presence (online dot, never history) + typing indicator authorization (Realtime broadcast).
-- 5. Story music (licensed library URL or the author's own recorded/imported sound) + personal sounds.
-- Rollback: see the block at the end of this file.

BEGIN;

-- ---------- 1. Posts ----------
ALTER TABLE public.posts DROP CONSTRAINT IF EXISTS posts_visibility_check;
ALTER TABLE public.posts ADD CONSTRAINT posts_visibility_check CHECK (visibility = ANY (ARRAY['public','friends','private']));

CREATE OR REPLACE FUNCTION public.can_view_content(owner uuid, vis text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT CASE
    WHEN auth.uid() IS NULL THEN false
    WHEN owner = auth.uid() THEN true
    WHEN vis = 'private' THEN false
    WHEN public.is_blocked_between(owner, auth.uid()) THEN false
    WHEN vis = 'public' AND NOT coalesce((SELECT is_private FROM profiles WHERE id = owner), false) THEN true
    ELSE public.are_friends(owner, auth.uid())
  END;
$$;

ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS show_on_profile boolean NOT NULL DEFAULT true;
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS media_fit text NOT NULL DEFAULT 'original';
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS media_aspect real;
ALTER TABLE public.posts DROP CONSTRAINT IF EXISTS posts_media_fit_check;
ALTER TABLE public.posts ADD CONSTRAINT posts_media_fit_check CHECK (media_fit = ANY (ARRAY['original','fit','fill']));
ALTER TABLE public.posts DROP CONSTRAINT IF EXISTS posts_media_aspect_check;
ALTER TABLE public.posts ADD CONSTRAINT posts_media_aspect_check CHECK (media_aspect IS NULL OR (media_aspect >= 0.2 AND media_aspect <= 5));
GRANT INSERT (show_on_profile, media_fit, media_aspect) ON public.posts TO authenticated;
GRANT UPDATE (show_on_profile, media_fit) ON public.posts TO authenticated;

-- ---------- 2. Comments ----------
ALTER TABLE public.comments ADD COLUMN IF NOT EXISTS parent_id uuid REFERENCES public.comments(id) ON DELETE CASCADE;
ALTER TABLE public.comments ADD COLUMN IF NOT EXISTS like_count integer NOT NULL DEFAULT 0;
ALTER TABLE public.comments ADD COLUMN IF NOT EXISTS edited_at timestamptz;
CREATE INDEX IF NOT EXISTS comments_post_created_idx ON public.comments (post_id, created_at);
CREATE INDEX IF NOT EXISTS comments_parent_idx ON public.comments (parent_id);
GRANT INSERT (parent_id) ON public.comments TO authenticated;
GRANT UPDATE (body) ON public.comments TO authenticated;

DROP POLICY IF EXISTS "comments update own" ON public.comments;
CREATE POLICY "comments update own" ON public.comments FOR UPDATE TO authenticated
  USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- Nobody can comment a post whose author blocked them (or that they blocked).
DROP POLICY IF EXISTS "comments not blocked" ON public.comments;
CREATE POLICY "comments not blocked" ON public.comments AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (NOT public.is_blocked_between(auth.uid(), (SELECT p.user_id FROM public.posts p WHERE p.id = post_id)));

CREATE OR REPLACE FUNCTION public.comments_guard()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public'
AS $$
DECLARE parent record;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF new.parent_id IS NOT NULL THEN
      SELECT post_id, parent_id INTO parent FROM comments WHERE id = new.parent_id;
      IF NOT FOUND OR parent.post_id <> new.post_id THEN
        RAISE EXCEPTION 'Réponse invalide.' USING ERRCODE = '22023';
      END IF;
      -- Replies stay one level deep: answering a reply attaches to its root comment.
      IF parent.parent_id IS NOT NULL THEN new.parent_id := parent.parent_id; END IF;
    END IF;
    new.like_count := 0;
    new.edited_at := NULL;
  ELSIF TG_OP = 'UPDATE' THEN
    IF new.body IS DISTINCT FROM old.body THEN new.edited_at := now(); END IF;
  END IF;
  RETURN new;
END;
$$;
DROP TRIGGER IF EXISTS comments_guard_trg ON public.comments;
CREATE TRIGGER comments_guard_trg BEFORE INSERT OR UPDATE ON public.comments FOR EACH ROW EXECUTE FUNCTION public.comments_guard();

CREATE TABLE IF NOT EXISTS public.comment_likes (
  comment_id uuid NOT NULL REFERENCES public.comments(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (comment_id, user_id)
);
ALTER TABLE public.comment_likes ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "comment likes readable" ON public.comment_likes;
CREATE POLICY "comment likes readable" ON public.comment_likes FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.comments c WHERE c.id = comment_id));
DROP POLICY IF EXISTS "comment likes insert own" ON public.comment_likes;
CREATE POLICY "comment likes insert own" ON public.comment_likes FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND EXISTS (SELECT 1 FROM public.comments c WHERE c.id = comment_id));
DROP POLICY IF EXISTS "comment likes delete own" ON public.comment_likes;
CREATE POLICY "comment likes delete own" ON public.comment_likes FOR DELETE TO authenticated USING (auth.uid() = user_id);
GRANT SELECT, DELETE ON public.comment_likes TO authenticated;
GRANT INSERT (comment_id, user_id) ON public.comment_likes TO authenticated;
GRANT ALL ON public.comment_likes TO service_role;

CREATE OR REPLACE FUNCTION public.bump_comment_likes()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN UPDATE comments SET like_count = like_count + 1 WHERE id = new.comment_id;
  ELSE UPDATE comments SET like_count = greatest(like_count - 1, 0) WHERE id = old.comment_id; END IF;
  RETURN NULL;
END;
$$;
DROP TRIGGER IF EXISTS comment_likes_count_trg ON public.comment_likes;
CREATE TRIGGER comment_likes_count_trg AFTER INSERT OR DELETE ON public.comment_likes FOR EACH ROW EXECUTE FUNCTION public.bump_comment_likes();

ALTER TABLE public.reports ADD COLUMN IF NOT EXISTS target_comment_id uuid REFERENCES public.comments(id) ON DELETE SET NULL;
GRANT INSERT (target_comment_id) ON public.reports TO authenticated;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'comments') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.comments;
  END IF;
END $$;

-- ---------- 3. Posts shared in conversations ----------
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS shared_post_id uuid REFERENCES public.posts(id) ON DELETE SET NULL;
GRANT INSERT (shared_post_id) ON public.messages TO authenticated;

-- ---------- 4. Presence & typing ----------
ALTER TABLE public.private_profiles ADD COLUMN IF NOT EXISTS hide_presence boolean NOT NULL DEFAULT false;
GRANT UPDATE (hide_presence) ON public.private_profiles TO authenticated;

-- One row per user, overwritten on each ping, deleted when going offline: no history is kept.
CREATE TABLE IF NOT EXISTS public.user_presence (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  last_seen timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.user_presence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_presence FROM anon, authenticated;
GRANT ALL ON public.user_presence TO service_role;

CREATE OR REPLACE FUNCTION public.presence_ping(online boolean)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RETURN; END IF;
  IF online AND NOT coalesce((SELECT hide_presence FROM private_profiles WHERE id = auth.uid()), false) THEN
    INSERT INTO user_presence (user_id, last_seen) VALUES (auth.uid(), now())
    ON CONFLICT (user_id) DO UPDATE SET last_seen = excluded.last_seen;
  ELSE
    DELETE FROM user_presence WHERE user_id = auth.uid();
  END IF;
END;
$$;

-- Returns only the ids that are online right now, among people I share a conversation with or
-- mutual friends; never blocked people, never people who hide their status, never a timestamp.
CREATE OR REPLACE FUNCTION public.online_among(ids uuid[])
 RETURNS SETOF uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT p.user_id FROM user_presence p
  LEFT JOIN private_profiles pp ON pp.id = p.user_id
  WHERE auth.uid() IS NOT NULL
    AND p.user_id = ANY (ids[1:200])
    AND p.user_id <> auth.uid()
    AND p.last_seen > now() - interval '75 seconds'
    AND NOT coalesce(pp.hide_presence, false)
    AND NOT public.is_blocked_between(p.user_id, auth.uid())
    AND (public.are_friends(p.user_id, auth.uid()) OR EXISTS (
      SELECT 1 FROM conversation_members a JOIN conversation_members b ON b.conversation_id = a.conversation_id
      WHERE a.user_id = auth.uid() AND b.user_id = p.user_id));
$$;
REVOKE ALL ON FUNCTION public.presence_ping(boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.online_among(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.presence_ping(boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.online_among(uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.typing_allowed(conv uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT conv IS NOT NULL AND public.is_conversation_member(conv) AND NOT EXISTS (
    SELECT 1 FROM conversation_members m JOIN blocks b
      ON (b.blocker_id = m.user_id AND b.blocked_id = auth.uid()) OR (b.blocker_id = auth.uid() AND b.blocked_id = m.user_id)
    WHERE m.conversation_id = conv);
$$;
REVOKE ALL ON FUNCTION public.typing_allowed(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.typing_allowed(uuid) TO authenticated;

-- Private Realtime channel "typing:<conversation id>": only members (not blocked) can listen or send.
DROP POLICY IF EXISTS "novameet typing read" ON realtime.messages;
CREATE POLICY "novameet typing read" ON realtime.messages FOR SELECT TO authenticated
  USING (realtime.topic() LIKE 'typing:%' AND public.typing_allowed(public.try_uuid(split_part(realtime.topic(), ':', 2))));
DROP POLICY IF EXISTS "novameet typing send" ON realtime.messages;
CREATE POLICY "novameet typing send" ON realtime.messages FOR INSERT TO authenticated
  WITH CHECK (realtime.topic() LIKE 'typing:%' AND public.typing_allowed(public.try_uuid(split_part(realtime.topic(), ':', 2))));

-- ---------- 5. Story music & personal sounds ----------
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS music_url text;
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS music_path text;
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS music_title text;
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS music_start real NOT NULL DEFAULT 0;
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS music_volume real NOT NULL DEFAULT 1;
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS original_volume real NOT NULL DEFAULT 1;
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS duration_seconds real;
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS clip_start real;
ALTER TABLE public.stories DROP CONSTRAINT IF EXISTS stories_music_check;
ALTER TABLE public.stories ADD CONSTRAINT stories_music_check CHECK (
  (music_url IS NULL OR music_url ~ '^https://')
  AND (music_path IS NULL OR split_part(music_path, '/', 1) = user_id::text)
  AND (music_title IS NULL OR char_length(music_title) <= 80)
  AND music_start >= 0 AND music_volume BETWEEN 0 AND 1 AND original_volume BETWEEN 0 AND 1
  AND (duration_seconds IS NULL OR duration_seconds BETWEEN 1 AND 60)
  AND (clip_start IS NULL OR clip_start >= 0));
GRANT INSERT (music_url, music_path, music_title, music_start, music_volume, original_volume, duration_seconds, clip_start, media_bucket)
  ON public.stories TO authenticated;

-- A story's own sound file is readable by whoever can see that story (stories RLS applies inside).
DROP POLICY IF EXISTS "private media story music" ON storage.objects;
CREATE POLICY "private media story music" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'private-media' AND EXISTS (SELECT 1 FROM public.stories s WHERE s.music_path = objects.name));

CREATE TABLE IF NOT EXISTS public.user_sounds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 60),
  path text NOT NULL,
  duration real CHECK (duration IS NULL OR (duration > 0 AND duration <= 120)),
  source text NOT NULL DEFAULT 'recording' CHECK (source = ANY (ARRAY['recording','import'])),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT user_sounds_path_owner CHECK (split_part(path, '/', 1) = user_id::text)
);
ALTER TABLE public.user_sounds ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "sounds own read" ON public.user_sounds;
CREATE POLICY "sounds own read" ON public.user_sounds FOR SELECT TO authenticated USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "sounds own insert" ON public.user_sounds;
CREATE POLICY "sounds own insert" ON public.user_sounds FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "sounds own delete" ON public.user_sounds;
CREATE POLICY "sounds own delete" ON public.user_sounds FOR DELETE TO authenticated USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "sounds own update" ON public.user_sounds;
CREATE POLICY "sounds own update" ON public.user_sounds FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
GRANT SELECT, DELETE ON public.user_sounds TO authenticated;
GRANT INSERT (user_id, title, path, duration, source), UPDATE (title) ON public.user_sounds TO authenticated;
GRANT ALL ON public.user_sounds TO service_role;

COMMIT;

-- ---------- Rollback (manual) ----------
-- DROP TABLE public.user_sounds; DROP POLICY "private media story music" ON storage.objects;
-- ALTER TABLE public.stories DROP CONSTRAINT stories_music_check, DROP COLUMN music_url, DROP COLUMN music_path,
--   DROP COLUMN music_title, DROP COLUMN music_start, DROP COLUMN music_volume, DROP COLUMN original_volume,
--   DROP COLUMN duration_seconds, DROP COLUMN clip_start;
-- DROP POLICY "novameet typing read" ON realtime.messages; DROP POLICY "novameet typing send" ON realtime.messages;
-- DROP FUNCTION public.typing_allowed(uuid), public.online_among(uuid[]), public.presence_ping(boolean);
-- DROP TABLE public.user_presence; ALTER TABLE public.private_profiles DROP COLUMN hide_presence;
-- ALTER TABLE public.messages DROP COLUMN shared_post_id; ALTER TABLE public.reports DROP COLUMN target_comment_id;
-- ALTER PUBLICATION supabase_realtime DROP TABLE public.comments;
-- DROP TABLE public.comment_likes; DROP TRIGGER comments_guard_trg ON public.comments;
-- DROP POLICY "comments update own" ON public.comments; DROP POLICY "comments not blocked" ON public.comments;
-- ALTER TABLE public.comments DROP COLUMN parent_id, DROP COLUMN like_count, DROP COLUMN edited_at;
-- ALTER TABLE public.posts DROP COLUMN show_on_profile, DROP COLUMN media_fit, DROP COLUMN media_aspect;
-- (only once no post uses 'private') restore posts_visibility_check to ('public','friends') and can_view_content without the 'private' line.
