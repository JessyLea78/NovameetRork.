-- 2026-12-15 — NovaMeet Social V4 (additif, réversible, aucune ligne existante supprimée/modifiée en masse).
-- Existant réutilisé (vérifié sur information_schema/pg_policies) : posts.publish_at (calendrier OWNER, #16),
-- posts.visibility 'public'|'friends'|'private', private_profiles.hide_presence + presence_ping/online_among (#11, migrés vers acting_uid),
-- messages.media_kind 'audio' + media_duration + bucket audio (migrations 11/15, #9), stories.music_* + user_sounds (#15),
-- notifications (table unique réutilisée, #2/#13), conversations/conversation_members 1-1 (étendues en groupes, #8).
-- Toutes les policies utilisent public.acting_uid() (migration 17). Les blocages sont respectés dans chaque lecture d'autrui.
-- Rollback : bloc commenté en fin de fichier.

BEGIN;

-- ============================================================ 1. Brouillons privés (#1)
CREATE TABLE IF NOT EXISTS public.post_drafts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL DEFAULT 'photo' CHECK (kind = ANY (ARRAY['photo','video','text'])),
  caption text,
  media_url text, media_path text,
  media_bucket text CHECK (media_bucket IS NULL OR media_bucket = ANY (ARRAY['media','private-media'])),
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (media_path IS NULL OR split_part(media_path,'/',1) = user_id::text));
ALTER TABLE public.post_drafts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "drafts own all" ON public.post_drafts;
CREATE POLICY "drafts own all" ON public.post_drafts TO authenticated
  USING (user_id = (SELECT public.acting_uid())) WITH CHECK (user_id = (SELECT public.acting_uid()));
GRANT SELECT, INSERT, UPDATE, DELETE ON public.post_drafts TO authenticated;
GRANT ALL ON public.post_drafts TO service_role;

-- ============================================================ Colonnes posts (#10, #12, #20, compteur reposts #3)
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS lang text;
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS pinned_at timestamptz;
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS comments_policy text NOT NULL DEFAULT 'everyone';
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS repost_count integer NOT NULL DEFAULT 0;
DO $$ BEGIN
  ALTER TABLE public.posts ADD CONSTRAINT posts_comments_policy_check CHECK (comments_policy = ANY (ARRAY['everyone','followers','mutuals','off']));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.posts ADD CONSTRAINT posts_lang_check CHECK (lang IS NULL OR char_length(lang) BETWEEN 2 AND 10);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
GRANT INSERT (lang, pinned_at, comments_policy) ON public.posts TO authenticated;
GRANT UPDATE (lang, pinned_at, comments_policy) ON public.posts TO authenticated;

-- #12 Épinglées : max 3 par profil (trigger).
CREATE OR REPLACE FUNCTION public.posts_pinned_guard() RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public' AS $$
BEGIN
  IF NEW.pinned_at IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.pinned_at IS NULL) THEN
    IF (SELECT count(*) FROM public.posts WHERE user_id = NEW.user_id AND pinned_at IS NOT NULL AND id <> NEW.id) >= 3 THEN
      RAISE EXCEPTION 'pinned_max_3' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS posts_pinned_guard_trg ON public.posts;
CREATE TRIGGER posts_pinned_guard_trg BEFORE INSERT OR UPDATE OF pinned_at ON public.posts FOR EACH ROW EXECUTE FUNCTION public.posts_pinned_guard();

-- ============================================================ 2. Publications collaboratives (#2)
CREATE TABLE IF NOT EXISTS public.post_collaborators (
  post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending' CHECK (status = ANY (ARRAY['pending','accepted','declined'])),
  invited_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, user_id), CHECK (user_id <> invited_by));
ALTER TABLE public.post_collaborators ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "collab readable parties" ON public.post_collaborators;
CREATE POLICY "collab readable parties" ON public.post_collaborators FOR SELECT TO authenticated
  USING (user_id = (SELECT public.acting_uid()) OR EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND p.user_id = (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "collab insert author" ON public.post_collaborators;
CREATE POLICY "collab insert author" ON public.post_collaborators FOR INSERT TO authenticated
  WITH CHECK (invited_by = (SELECT public.acting_uid()) AND status = 'pending'
    AND EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND p.user_id = (SELECT public.acting_uid()))
    AND NOT public.is_blocked_between((SELECT public.acting_uid()), user_id));
DROP POLICY IF EXISTS "collab update invited" ON public.post_collaborators;
CREATE POLICY "collab update invited" ON public.post_collaborators FOR UPDATE TO authenticated
  USING (user_id = (SELECT public.acting_uid())) WITH CHECK (user_id = (SELECT public.acting_uid()));
DROP POLICY IF EXISTS "collab delete author" ON public.post_collaborators;
CREATE POLICY "collab delete author" ON public.post_collaborators FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND p.user_id = (SELECT public.acting_uid())));
GRANT SELECT, INSERT, UPDATE, DELETE ON public.post_collaborators TO authenticated;
GRANT ALL ON public.post_collaborators TO service_role;
-- Un co-auteur accepté peut voir le post même si visibility='private'.
DROP POLICY IF EXISTS "posts readable accepted collaborator" ON public.posts;
CREATE POLICY "posts readable accepted collaborator" ON public.posts FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.post_collaborators c WHERE c.post_id = id AND c.user_id = (SELECT public.acting_uid()) AND c.status = 'accepted'))
  ;
-- NB: les policies permissives SELECT sont en OU ; "posts readable" + celle-ci + "scheduled hidden" (restrictive) s'appliquent.

CREATE OR REPLACE FUNCTION public.invite_collaborator(p_post uuid, p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE author uuid;
BEGIN
  SELECT user_id INTO author FROM public.posts WHERE id = p_post;
  IF author IS NULL OR author <> public.acting_uid() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF p_user = author OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user) THEN RAISE EXCEPTION 'invalid_user' USING ERRCODE = '22023'; END IF;
  IF public.is_blocked_between(author, p_user) THEN RAISE EXCEPTION 'blocked' USING ERRCODE = '42501'; END IF;
  INSERT INTO public.post_collaborators(post_id, user_id, invited_by, status) VALUES (p_post, p_user, author, 'pending')
  ON CONFLICT (post_id, user_id) DO UPDATE SET status = 'pending', updated_at = now();
  INSERT INTO public.notifications(user_id, actor_id, kind, post_id, body) VALUES (p_user, author, 'collab_invite', p_post, 'collaboration_invite');
END $$;
CREATE OR REPLACE FUNCTION public.respond_collaborator(p_post uuid, p_accept boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE author uuid;
BEGIN
  UPDATE public.post_collaborators SET status = CASE WHEN p_accept THEN 'accepted' ELSE 'declined' END, updated_at = now()
   WHERE post_id = p_post AND user_id = public.acting_uid() AND status = 'pending'
  RETURNING invited_by INTO author;
  IF author IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF NOT public.is_blocked_between(author, public.acting_uid()) THEN
    INSERT INTO public.notifications(user_id, actor_id, kind, post_id, body) VALUES (author, public.acting_uid(), 'collab_response', p_post, CASE WHEN p_accept THEN 'collaboration_acceptee' ELSE 'collaboration_refusee' END);
  END IF;
END $$;
REVOKE ALL ON FUNCTION public.invite_collaborator(uuid,uuid), public.respond_collaborator(uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.invite_collaborator(uuid,uuid), public.respond_collaborator(uuid,boolean) TO authenticated;

-- ============================================================ 3. Republications (#3)
CREATE TABLE IF NOT EXISTS public.reposts (
  user_id uuid NOT NULL DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY (user_id, post_id));
ALTER TABLE public.reposts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "reposts readable" ON public.reposts;
CREATE POLICY "reposts readable" ON public.reposts FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND public.can_view_content(p.user_id, p.visibility)));
DROP POLICY IF EXISTS "reposts insert own visible" ON public.reposts;
CREATE POLICY "reposts insert own visible" ON public.reposts FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT public.acting_uid()) AND EXISTS (
    SELECT 1 FROM public.posts p WHERE p.id = post_id AND p.visibility <> 'private' AND public.can_view_content(p.user_id, p.visibility)));
DROP POLICY IF EXISTS "reposts delete own" ON public.reposts;
CREATE POLICY "reposts delete own" ON public.reposts FOR DELETE TO authenticated USING (user_id = (SELECT public.acting_uid()));
GRANT SELECT, INSERT, DELETE ON public.reposts TO authenticated;
GRANT ALL ON public.reposts TO service_role;
CREATE OR REPLACE FUNCTION public.bump_repost_count() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN UPDATE public.posts SET repost_count = repost_count + 1 WHERE id = NEW.post_id;
  ELSE UPDATE public.posts SET repost_count = GREATEST(repost_count - 1, 0) WHERE id = OLD.post_id; END IF;
  RETURN NULL; END $$;
DROP TRIGGER IF EXISTS reposts_count_trg ON public.reposts;
CREATE TRIGGER reposts_count_trg AFTER INSERT OR DELETE ON public.reposts FOR EACH ROW EXECUTE FUNCTION public.bump_repost_count();

-- ============================================================ 4. Amis proches + stories close_friends (#4)
CREATE TABLE IF NOT EXISTS public.close_friends (
  owner_id uuid NOT NULL DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  friend_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY (owner_id, friend_id), CHECK (owner_id <> friend_id));
ALTER TABLE public.close_friends ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "close friends readable parties" ON public.close_friends;
CREATE POLICY "close friends readable parties" ON public.close_friends FOR SELECT TO authenticated
  USING ((owner_id = (SELECT public.acting_uid()) OR friend_id = (SELECT public.acting_uid())) AND NOT public.is_blocked_between(owner_id, friend_id));
DROP POLICY IF EXISTS "close friends insert own mutual" ON public.close_friends;
CREATE POLICY "close friends insert own mutual" ON public.close_friends FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT public.acting_uid()) AND public.are_friends(owner_id, friend_id) AND NOT public.is_blocked_between(owner_id, friend_id));
DROP POLICY IF EXISTS "close friends delete own" ON public.close_friends;
CREATE POLICY "close friends delete own" ON public.close_friends FOR DELETE TO authenticated USING (owner_id = (SELECT public.acting_uid()));
GRANT SELECT, INSERT, DELETE ON public.close_friends TO authenticated;
GRANT ALL ON public.close_friends TO service_role;

ALTER TABLE public.stories DROP CONSTRAINT IF EXISTS stories_visibility_check;
ALTER TABLE public.stories ADD CONSTRAINT stories_visibility_check CHECK (visibility = ANY (ARRAY['public','friends','close_friends']));
DROP POLICY IF EXISTS "stories readable" ON public.stories;
CREATE POLICY "stories readable" ON public.stories FOR SELECT TO authenticated
  USING (user_id = (SELECT public.acting_uid()) OR (expires_at > now() AND (
    (visibility = 'close_friends' AND EXISTS (SELECT 1 FROM public.close_friends cf WHERE cf.owner_id = user_id AND cf.friend_id = (SELECT public.acting_uid())) AND NOT public.is_blocked_between(user_id, (SELECT public.acting_uid())))
    OR (visibility <> 'close_friends' AND public.can_view_content(user_id, visibility)))));

-- ============================================================ 5. Stories à la une (#5)
CREATE TABLE IF NOT EXISTS public.story_highlights (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 40),
  cover_url text, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS public.highlight_items (
  highlight_id uuid NOT NULL REFERENCES public.story_highlights(id) ON DELETE CASCADE,
  story_id uuid NOT NULL REFERENCES public.stories(id) ON DELETE CASCADE,
  position integer NOT NULL CHECK (position >= 0), created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (highlight_id, story_id));
ALTER TABLE public.story_highlights ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.highlight_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "highlights readable" ON public.story_highlights;
CREATE POLICY "highlights readable" ON public.story_highlights FOR SELECT TO authenticated
  USING (NOT public.is_blocked_between(user_id, (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "highlights own write" ON public.story_highlights;
CREATE POLICY "highlights own write" ON public.story_highlights TO authenticated
  USING (user_id = (SELECT public.acting_uid())) WITH CHECK (user_id = (SELECT public.acting_uid()));
DROP POLICY IF EXISTS "highlight items readable" ON public.highlight_items;
CREATE POLICY "highlight items readable" ON public.highlight_items FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.story_highlights h WHERE h.id = highlight_id AND NOT public.is_blocked_between(h.user_id, (SELECT public.acting_uid()))));
DROP POLICY IF EXISTS "highlight items own write" ON public.highlight_items;
CREATE POLICY "highlight items own write" ON public.highlight_items TO authenticated
  USING (EXISTS (SELECT 1 FROM public.story_highlights h WHERE h.id = highlight_id AND h.user_id = (SELECT public.acting_uid())))
  WITH CHECK (EXISTS (SELECT 1 FROM public.story_highlights h JOIN public.stories s ON s.id = story_id WHERE h.id = highlight_id AND h.user_id = (SELECT public.acting_uid()) AND s.user_id = h.user_id));
GRANT SELECT, INSERT, UPDATE, DELETE ON public.story_highlights, public.highlight_items TO authenticated;
GRANT ALL ON public.story_highlights, public.highlight_items TO service_role;

-- ============================================================ 6. Notes temporaires de profil (#6)
CREATE TABLE IF NOT EXISTS public.profile_notes (
  user_id uuid PRIMARY KEY DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 60),
  updated_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '24 hours'),
  CHECK (expires_at <= updated_at + interval '25 hours'));
ALTER TABLE public.profile_notes ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "profile notes mutual read" ON public.profile_notes;
CREATE POLICY "profile notes mutual read" ON public.profile_notes FOR SELECT TO authenticated
  USING (user_id = (SELECT public.acting_uid()) OR (expires_at > now() AND public.are_friends(user_id, (SELECT public.acting_uid())) AND NOT public.is_blocked_between(user_id, (SELECT public.acting_uid()))));
DROP POLICY IF EXISTS "profile notes own write" ON public.profile_notes;
CREATE POLICY "profile notes own write" ON public.profile_notes TO authenticated
  USING (user_id = (SELECT public.acting_uid())) WITH CHECK (user_id = (SELECT public.acting_uid()));
GRANT SELECT, INSERT, UPDATE, DELETE ON public.profile_notes TO authenticated;
GRANT ALL ON public.profile_notes TO service_role;

-- ============================================================ 7. Chaînes communautaires (#7)
CREATE TABLE IF NOT EXISTS public.channels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 60),
  description text CHECK (description IS NULL OR char_length(description) <= 300),
  created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS public.channel_members (
  channel_id uuid NOT NULL REFERENCES public.channels(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role text NOT NULL DEFAULT 'member' CHECK (role = ANY (ARRAY['admin','member'])),
  joined_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY (channel_id, user_id));
CREATE TABLE IF NOT EXISTS public.channel_posts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  channel_id uuid NOT NULL REFERENCES public.channels(id) ON DELETE CASCADE,
  author_id uuid NOT NULL DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 2000),
  media_url text, media_path text, created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (media_path IS NULL OR split_part(media_path,'/',1) = author_id::text));
ALTER TABLE public.channels ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.channel_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.channel_posts ENABLE ROW LEVEL SECURITY;
CREATE OR REPLACE FUNCTION public.channel_owner_member() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN INSERT INTO public.channel_members(channel_id, user_id, role) VALUES (NEW.id, NEW.owner_id, 'admin') ON CONFLICT DO NOTHING; RETURN NEW; END $$;
DROP TRIGGER IF EXISTS channels_owner_member_trg ON public.channels;
CREATE TRIGGER channels_owner_member_trg AFTER INSERT ON public.channels FOR EACH ROW EXECUTE FUNCTION public.channel_owner_member();
DROP POLICY IF EXISTS "channels readable member" ON public.channels;
CREATE POLICY "channels readable member" ON public.channels FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.channel_members m WHERE m.channel_id = id AND m.user_id = (SELECT public.acting_uid())) AND NOT public.is_blocked_between(owner_id, (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "channels insert own" ON public.channels;
CREATE POLICY "channels insert own" ON public.channels FOR INSERT TO authenticated WITH CHECK (owner_id = (SELECT public.acting_uid()));
DROP POLICY IF EXISTS "channels update owner" ON public.channels;
CREATE POLICY "channels update owner" ON public.channels FOR UPDATE TO authenticated USING (owner_id = (SELECT public.acting_uid())) WITH CHECK (owner_id = (SELECT public.acting_uid()));
DROP POLICY IF EXISTS "channel members readable" ON public.channel_members;
CREATE POLICY "channel members readable" ON public.channel_members FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.channel_members m WHERE m.channel_id = channel_id AND m.user_id = (SELECT public.acting_uid())));
DROP POLICY IF EXISTS "channel members insert owner admin" ON public.channel_members;
CREATE POLICY "channel members insert owner admin" ON public.channel_members FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM public.channels c WHERE c.id = channel_id AND (c.owner_id = (SELECT public.acting_uid()) OR EXISTS (SELECT 1 FROM public.channel_members a WHERE a.channel_id = c.id AND a.user_id = (SELECT public.acting_uid()) AND a.role = 'admin'))) AND NOT public.is_blocked_between((SELECT public.acting_uid()), user_id));
DROP POLICY IF EXISTS "channel posts readable member" ON public.channel_posts;
CREATE POLICY "channel posts readable member" ON public.channel_posts FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.channel_members m JOIN public.channels c ON c.id = m.channel_id WHERE m.channel_id = channel_id AND m.user_id = (SELECT public.acting_uid()) AND NOT public.is_blocked_between(c.owner_id, (SELECT public.acting_uid())) AND NOT public.is_blocked_between(author_id, (SELECT public.acting_uid()))));
DROP POLICY IF EXISTS "channel posts publish owner admin" ON public.channel_posts;
CREATE POLICY "channel posts publish owner admin" ON public.channel_posts FOR INSERT TO authenticated
  WITH CHECK (author_id = (SELECT public.acting_uid()) AND EXISTS (SELECT 1 FROM public.channels c WHERE c.id = channel_id AND (c.owner_id = (SELECT public.acting_uid()) OR EXISTS (SELECT 1 FROM public.channel_members m WHERE m.channel_id = c.id AND m.user_id = (SELECT public.acting_uid()) AND m.role = 'admin'))));
DROP POLICY IF EXISTS "channel posts delete author owner" ON public.channel_posts;
CREATE POLICY "channel posts delete author owner" ON public.channel_posts FOR DELETE TO authenticated
  USING (author_id = (SELECT public.acting_uid()) OR EXISTS (SELECT 1 FROM public.channels c WHERE c.id = channel_id AND c.owner_id = (SELECT public.acting_uid())));
GRANT SELECT, INSERT, UPDATE ON public.channels TO authenticated;
GRANT SELECT, INSERT, DELETE, UPDATE ON public.channel_members TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.channel_posts TO authenticated;
GRANT ALL ON public.channels, public.channel_members, public.channel_posts TO service_role;
-- Un membre ne peut pas s'auto-promouvoir admin.
REVOKE UPDATE (role) ON public.channel_members FROM authenticated;

-- ============================================================ 8. Groupes de discussion (#8, étend 1-1)
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS kind text NOT NULL DEFAULT 'direct';
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS title text;
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
DO $$ BEGIN ALTER TABLE public.conversations ADD CONSTRAINT conversations_kind_check CHECK (kind = ANY (ARRAY['direct','group'])); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
ALTER TABLE public.conversation_members ADD COLUMN IF NOT EXISTS role text NOT NULL DEFAULT 'member';
DO $$ BEGIN ALTER TABLE public.conversation_members ADD CONSTRAINT conversation_members_role_check CHECK (role = ANY (ARRAY['owner','admin','member'])); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
GRANT UPDATE (title, kind) ON public.conversations TO authenticated;
CREATE OR REPLACE FUNCTION public.create_group_conversation(p_title text, p_member_ids uuid[]) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE cid uuid; me uuid := public.acting_uid(); mid uuid;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF char_length(coalesce(p_title,'')) NOT BETWEEN 1 AND 60 THEN RAISE EXCEPTION 'invalid_title' USING ERRCODE = '22023'; END IF;
  INSERT INTO public.conversations(kind, title, created_by, last_message_at) VALUES ('group', p_title, me, now()) RETURNING id INTO cid;
  INSERT INTO public.conversation_members(conversation_id, user_id, role) VALUES (cid, me, 'owner');
  FOREACH mid IN ARRAY coalesce(p_member_ids, ARRAY[]::uuid[]) LOOP
    IF mid <> me AND EXISTS (SELECT 1 FROM public.profiles WHERE id = mid) AND NOT public.is_blocked_between(me, mid) THEN
      INSERT INTO public.conversation_members(conversation_id, user_id, role) VALUES (cid, mid, 'member') ON CONFLICT DO NOTHING;
    END IF;
  END LOOP;
  RETURN cid;
END $$;
REVOKE ALL ON FUNCTION public.create_group_conversation(text,uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_group_conversation(text,uuid[]) TO authenticated;
-- #9 Messages vocaux : déjà supportés (messages.media_kind='audio', media_duration 0..600 depuis 11_dm_media, bucket audio depuis 15). Rien à ajouter.

-- ============================================================ 11. Mode invisible (#11, réutilise hide_presence existant)
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS invisible boolean NOT NULL DEFAULT false;
GRANT UPDATE (invisible) ON public.profiles TO authenticated;
CREATE OR REPLACE FUNCTION public.presence_ping(online boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := public.acting_uid();
BEGIN
  IF me IS NULL THEN RETURN; END IF;
  IF online AND NOT coalesce((SELECT hide_presence FROM public.private_profiles WHERE id = me), false)
     AND NOT coalesce((SELECT invisible FROM public.profiles WHERE id = me), false) THEN
    INSERT INTO public.user_presence(user_id, last_seen) VALUES (me, now())
    ON CONFLICT (user_id) DO UPDATE SET last_seen = excluded.last_seen;
  ELSE DELETE FROM public.user_presence WHERE user_id = me; END IF;
END $$;
CREATE OR REPLACE FUNCTION public.online_among(ids uuid[]) RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT p.user_id FROM public.user_presence p
  LEFT JOIN public.private_profiles pp ON pp.id = p.user_id
  LEFT JOIN public.profiles pr ON pr.id = p.user_id
  WHERE public.acting_uid() IS NOT NULL
    AND p.user_id = ANY (ids[1:200]) AND p.user_id <> public.acting_uid()
    AND p.last_seen > now() - interval '75 seconds'
    AND NOT coalesce(pp.hide_presence, false) AND NOT coalesce(pr.invisible, false)
    AND NOT public.is_blocked_between(p.user_id, public.acting_uid())
    AND (public.are_friends(p.user_id, public.acting_uid()) OR EXISTS (
      SELECT 1 FROM public.conversation_members a JOIN public.conversation_members b ON b.conversation_id = a.conversation_id
      WHERE a.user_id = public.acting_uid() AND b.user_id = p.user_id));
$$;
REVOKE ALL ON FUNCTION public.presence_ping(boolean), public.online_among(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.presence_ping(boolean), public.online_among(uuid[]) TO authenticated;

-- ============================================================ 13. Mentions (#13) + préférence notify_mentions
ALTER TABLE public.private_profiles ADD COLUMN IF NOT EXISTS notify_mentions boolean NOT NULL DEFAULT true;
GRANT UPDATE (notify_mentions) ON public.private_profiles TO authenticated;
CREATE TABLE IF NOT EXISTS public.mentions (
  post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  mentioned_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  mentioned_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  username text NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, mentioned_user_id));
ALTER TABLE public.mentions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "mentions readable parties" ON public.mentions;
CREATE POLICY "mentions readable parties" ON public.mentions FOR SELECT TO authenticated
  USING (mentioned_user_id = (SELECT public.acting_uid()) OR mentioned_by = (SELECT public.acting_uid()));
GRANT SELECT ON public.mentions TO authenticated;
GRANT ALL ON public.mentions TO service_role;
CREATE OR REPLACE FUNCTION public.posts_mentions_trg() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uname text; target uuid; inserted boolean;
BEGIN
  IF NEW.caption IS NULL OR NEW.caption = '' THEN RETURN NEW; END IF;
  FOR uname IN SELECT DISTINCT lower(m[1]) FROM regexp_matches(NEW.caption, '@([A-Za-z0-9_.]{2,30})', 'g') AS m LOOP
    SELECT id INTO target FROM public.profiles WHERE lower(username) = uname;
    IF target IS NULL OR target = NEW.user_id THEN CONTINUE; END IF;
    IF public.is_blocked_between(NEW.user_id, target) THEN CONTINUE; END IF;
    INSERT INTO public.mentions(post_id, mentioned_user_id, mentioned_by, username) VALUES (NEW.id, target, NEW.user_id, uname)
    ON CONFLICT (post_id, mentioned_user_id) DO NOTHING RETURNING true INTO inserted;
    IF inserted AND NOT public.is_blocked_between(NEW.user_id, target)
       AND coalesce((SELECT notify_mentions FROM public.private_profiles WHERE id = target), true) THEN
      INSERT INTO public.notifications(user_id, actor_id, kind, post_id, body) VALUES (target, NEW.user_id, 'mention', NEW.id, '@' || uname);
    END IF;
  END LOOP;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS posts_mentions_trg ON public.posts;
CREATE TRIGGER posts_mentions_trg AFTER INSERT OR UPDATE OF caption ON public.posts FOR EACH ROW EXECUTE FUNCTION public.posts_mentions_trg();

-- ============================================================ 14. Carrousels (#14)
CREATE TABLE IF NOT EXISTS public.post_media (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  position integer NOT NULL CHECK (position BETWEEN 0 AND 9),
  kind text NOT NULL CHECK (kind = ANY (ARRAY['photo','video'])),
  media_url text, media_path text,
  media_bucket text CHECK (media_bucket IS NULL OR media_bucket = ANY (ARRAY['media','private-media'])),
  width integer, height integer, created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (post_id, position));
-- media_path ownership vérifié par le trigger ci-dessous (un CHECK ne peut pas lire la table parente).
ALTER TABLE public.post_media ENABLE ROW LEVEL SECURITY;
CREATE OR REPLACE FUNCTION public.post_media_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE author uuid;
BEGIN
  SELECT user_id INTO author FROM public.posts WHERE id = NEW.post_id;
  IF TG_OP <> 'DELETE' AND NEW.media_path IS NOT NULL AND split_part(NEW.media_path,'/',1) <> author::text AND split_part(NEW.media_path,'/',1) <> public.acting_uid()::text THEN
    RAISE EXCEPTION 'media_path_owner' USING ERRCODE = '42501'; END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
DROP TRIGGER IF EXISTS post_media_guard_trg ON public.post_media;
CREATE TRIGGER post_media_guard_trg BEFORE INSERT OR UPDATE ON public.post_media FOR EACH ROW EXECUTE FUNCTION public.post_media_guard();
DROP POLICY IF EXISTS "post media readable visible" ON public.post_media;
CREATE POLICY "post media readable visible" ON public.post_media FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND (public.can_view_content(p.user_id, p.visibility) OR EXISTS (SELECT 1 FROM public.post_collaborators c WHERE c.post_id = p.id AND c.user_id = (SELECT public.acting_uid()) AND c.status = 'accepted'))));
DROP POLICY IF EXISTS "post media write author" ON public.post_media;
CREATE POLICY "post media write author" ON public.post_media TO authenticated
  USING (EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND p.user_id = (SELECT public.acting_uid())))
  WITH CHECK (EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id AND p.user_id = (SELECT public.acting_uid())));
GRANT SELECT, INSERT, UPDATE, DELETE ON public.post_media TO authenticated;
GRANT ALL ON public.post_media TO service_role;

-- ============================================================ 15. Musique de profil (#15, bibliothèque autorisée existante : stories music_url https / user_sounds)
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS profile_music jsonb;
GRANT UPDATE (profile_music) ON public.profiles TO authenticated;
CREATE OR REPLACE FUNCTION public.profiles_music_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF NEW.profile_music IS NOT NULL THEN
    IF jsonb_typeof(NEW.profile_music) <> 'object' THEN RAISE EXCEPTION 'profile_music_invalid' USING ERRCODE = '22023'; END IF;
    IF NEW.profile_music ->> 'kind' = 'library' THEN
      IF coalesce(NEW.profile_music ->> 'url','') !~ '^https://' THEN RAISE EXCEPTION 'profile_music_invalid' USING ERRCODE = '22023'; END IF;
    ELSIF NEW.profile_music ->> 'kind' = 'own_sound' THEN
      IF NOT EXISTS (SELECT 1 FROM public.user_sounds s WHERE s.id = (NEW.profile_music ->> 'sound_id')::uuid AND s.user_id = NEW.id) THEN
        RAISE EXCEPTION 'profile_music_invalid' USING ERRCODE = '22023'; END IF;
    ELSE RAISE EXCEPTION 'profile_music_invalid' USING ERRCODE = '22023'; END IF;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS profiles_music_guard_trg ON public.profiles;
CREATE TRIGGER profiles_music_guard_trg BEFORE INSERT OR UPDATE OF profile_music ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.profiles_music_guard();

-- ============================================================ 17. Nova Trends (#17, interactions réelles uniquement)
CREATE OR REPLACE FUNCTION public.trending_hashtags(p_hours integer DEFAULT 24)
RETURNS TABLE(hashtag text, score integer, distinct_users bigint, interactions bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE h integer := GREATEST(coalesce(p_hours,24), 1);
BEGIN
  IF public.acting_uid() IS NULL THEN RETURN; END IF;
  RETURN QUERY
  WITH ev AS (
    SELECT l.user_id AS actor, p.id AS pid FROM public.likes l JOIN public.posts p ON p.id = l.post_id
     WHERE l.created_at >= now() - make_interval(hours => h) AND public.can_view_content(p.user_id, p.visibility)
    UNION ALL
    SELECT c.user_id, p.id FROM public.comments c JOIN public.posts p ON p.id = c.post_id
     WHERE c.created_at >= now() - make_interval(hours => h) AND public.can_view_content(p.user_id, p.visibility)
    UNION ALL
    SELECT r.user_id, p.id FROM public.reposts r JOIN public.posts p ON p.id = r.post_id
     WHERE r.created_at >= now() - make_interval(hours => h) AND public.can_view_content(p.user_id, p.visibility)
    UNION ALL
    SELECT s.user_id, p.id FROM public.post_shares s JOIN public.posts p ON p.id = s.post_id
     WHERE s.day >= (now() - make_interval(hours => h))::date AND public.can_view_content(p.user_id, p.visibility)
  ), tags AS (
    SELECT lower(ltrim(t, '#')) AS tag, e.actor FROM ev e JOIN public.posts p ON p.id = e.pid, unnest(coalesce(p.hashtags, ARRAY[]::text[])) AS t
  )
  SELECT tag AS hashtag, (count(*) + count(DISTINCT actor)*2)::integer AS score, count(DISTINCT actor) AS distinct_users, count(*) AS interactions
  FROM tags WHERE tag <> '' GROUP BY tag ORDER BY score DESC, interactions DESC LIMIT 50;
END $$;
REVOKE ALL ON FUNCTION public.trending_hashtags(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.trending_hashtags(integer) TO authenticated;

-- ============================================================ 18. Nova Memories (#18)
CREATE OR REPLACE FUNCTION public.my_memories() RETURNS SETOF public.posts
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT p.* FROM public.posts p WHERE p.user_id = public.acting_uid()
    AND ( (to_char(p.created_at,'MM-DD') = to_char(now(),'MM-DD') AND extract(year FROM p.created_at) = extract(year FROM now()) - 1)
       OR (extract(day FROM p.created_at) = extract(day FROM now()) AND extract(month FROM p.created_at) = extract(month FROM now() - interval '1 month') AND extract(year FROM p.created_at) = extract(year FROM now() - interval '1 month')) )
  ORDER BY p.created_at DESC;
$$;
REVOKE ALL ON FUNCTION public.my_memories() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_memories() TO authenticated;

-- ============================================================ 19. Personnalisation du fil (#19)
CREATE TABLE IF NOT EXISTS public.feed_preferences (
  user_id uuid PRIMARY KEY DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  mode text NOT NULL DEFAULT 'for_you' CHECK (mode = ANY (ARRAY['for_you','following','recent'])),
  muted_hashtags text[] NOT NULL DEFAULT ARRAY[]::text[],
  hidden_profiles uuid[] NOT NULL DEFAULT ARRAY[]::uuid[],
  updated_at timestamptz NOT NULL DEFAULT now());
ALTER TABLE public.feed_preferences ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "feed prefs own all" ON public.feed_preferences;
CREATE POLICY "feed prefs own all" ON public.feed_preferences TO authenticated
  USING (user_id = (SELECT public.acting_uid())) WITH CHECK (user_id = (SELECT public.acting_uid()));
GRANT SELECT, INSERT, UPDATE, DELETE ON public.feed_preferences TO authenticated;
GRANT ALL ON public.feed_preferences TO service_role;

-- ============================================================ 20. Contrôle des commentaires (#20)
CREATE TABLE IF NOT EXISTS public.user_comment_filters (
  user_id uuid NOT NULL DEFAULT public.acting_uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  phrase text NOT NULL CHECK (char_length(phrase) BETWEEN 1 AND 60),
  created_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY (user_id, phrase));
ALTER TABLE public.user_comment_filters ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "comment filters own all" ON public.user_comment_filters;
CREATE POLICY "comment filters own all" ON public.user_comment_filters TO authenticated
  USING (user_id = (SELECT public.acting_uid())) WITH CHECK (user_id = (SELECT public.acting_uid()));
GRANT SELECT, INSERT, DELETE ON public.user_comment_filters TO authenticated;
GRANT ALL ON public.user_comment_filters TO service_role;
DROP POLICY IF EXISTS "comments policy restrictive" ON public.comments;
CREATE POLICY "comments policy restrictive" ON public.comments AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM public.posts p WHERE p.id = post_id
    AND CASE p.comments_policy
      WHEN 'off' THEN false
      WHEN 'everyone' THEN true
      WHEN 'followers' THEN EXISTS (SELECT 1 FROM public.follows f WHERE f.follower_id = (SELECT public.acting_uid()) AND f.following_id = p.user_id)
      WHEN 'mutuals' THEN public.are_friends(p.user_id, (SELECT public.acting_uid()))
      ELSE true END
    AND NOT EXISTS (SELECT 1 FROM public.user_comment_filters cf WHERE cf.user_id = p.user_id AND position(lower(cf.phrase) IN lower(comments.body)) > 0)));

COMMIT;

-- ---------- Rollback (manuel, commenté) ----------
-- DROP POLICY "comments policy restrictive" ON public.comments; DROP TABLE public.user_comment_filters;
-- DROP TABLE public.feed_preferences; DROP FUNCTION public.my_memories(); DROP FUNCTION public.trending_hashtags(integer);
-- DROP TRIGGER profiles_music_guard_trg ON public.profiles; DROP FUNCTION public.profiles_music_guard();
-- ALTER TABLE public.profiles DROP COLUMN profile_music, DROP COLUMN invisible;
-- DROP TRIGGER post_media_guard_trg ON public.post_media; DROP TABLE public.post_media;
-- DROP TRIGGER posts_mentions_trg ON public.posts; DROP FUNCTION public.posts_mentions_trg(); DROP TABLE public.mentions;
-- ALTER TABLE public.private_profiles DROP COLUMN notify_mentions;
-- DROP FUNCTION public.create_group_conversation(text,uuid[]);
-- ALTER TABLE public.conversation_members DROP CONSTRAINT conversation_members_role_check, DROP COLUMN role;
-- ALTER TABLE public.conversations DROP CONSTRAINT conversations_kind_check, DROP COLUMN kind, DROP COLUMN title, DROP COLUMN created_by;
-- DROP TABLE public.channel_posts, public.channel_members, public.channels; DROP FUNCTION public.channel_owner_member();
-- DROP TABLE public.profile_notes; DROP TABLE public.highlight_items, public.story_highlights;
-- DROP POLICY "stories readable" ON public.stories; ALTER TABLE public.stories DROP CONSTRAINT stories_visibility_check; ALTER TABLE public.stories ADD CONSTRAINT stories_visibility_check CHECK (visibility = ANY (ARRAY['public','friends']));
-- DROP TABLE public.close_friends; DROP TRIGGER reposts_count_trg ON public.reposts; DROP FUNCTION public.bump_repost_count(); DROP TABLE public.reposts;
-- DROP POLICY "posts readable accepted collaborator" ON public.posts; DROP FUNCTION public.invite_collaborator(uuid,uuid), public.respond_collaborator(uuid,boolean); DROP TABLE public.post_collaborators;
-- DROP TRIGGER posts_pinned_guard_trg ON public.posts; DROP FUNCTION public.posts_pinned_guard();
-- ALTER TABLE public.posts DROP COLUMN lang, DROP COLUMN pinned_at, DROP COLUMN comments_policy, DROP COLUMN repost_count;
-- DROP TABLE public.post_drafts;
-- Restaurer presence_ping/online_among d'origine (migration 14) si profiles.invisible est retiré avant les fonctions.
