-- Minimal isolated PostgreSQL fixture for Build 51 draft migrations/tests only.
-- This is not a substitute for replaying the complete Supabase production schema.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE TABLE auth.users (
  id uuid PRIMARY KEY, aud text, role text, email text, email_confirmed_at timestamptz,
  last_sign_in_at timestamptz, created_at timestamptz DEFAULT now()
);
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT coalesce(
   nullif(current_setting('request.jwt.claim.sub', true), '')::uuid,
   (nullif(current_setting('request.jwt.claims', true), '')::jsonb->>'sub')::uuid
 )
$$;
CREATE OR REPLACE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
 SELECT coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;
CREATE TABLE public.profiles (
 id uuid PRIMARY KEY, username text UNIQUE, is_verified boolean DEFAULT false
);
CREATE TABLE public.private_profiles (
 id uuid PRIMARY KEY REFERENCES public.profiles(id), notify_mentions boolean DEFAULT true,
 notify_comments boolean DEFAULT true
);
CREATE OR REPLACE FUNCTION public.fixture_new_profile() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 INSERT INTO public.profiles(id) VALUES (NEW.id) ON CONFLICT DO NOTHING;
 INSERT INTO public.private_profiles(id) VALUES (NEW.id) ON CONFLICT DO NOTHING;
 RETURN NEW;
END $$;
CREATE TRIGGER fixture_new_profile AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.fixture_new_profile();
CREATE TABLE public.blocks(blocker_id uuid NOT NULL, blocked_id uuid NOT NULL, PRIMARY KEY(blocker_id,blocked_id));
CREATE OR REPLACE FUNCTION public.acting_uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT auth.uid() $$;
CREATE OR REPLACE FUNCTION public.is_blocked_between(a uuid,b uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS (SELECT 1 FROM public.blocks WHERE (blocker_id=a AND blocked_id=b) OR (blocker_id=b AND blocked_id=a))
$$;
CREATE OR REPLACE FUNCTION public.can_view_content(owner_id uuid, visibility text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT visibility='public' OR owner_id=public.acting_uid()
$$;
CREATE TABLE public.notifications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid, actor_id uuid, kind text NOT NULL,
 post_id uuid, body text, created_at timestamptz DEFAULT now(),
 CONSTRAINT notifications_kind_check CHECK (kind = ANY (ARRAY[
  'follow','like','comment','mention','message','story','live','invite','call','world','match',
  'founder_welcome','live_cohost','collab_invite','collab_response','channel_post','live_invite',
  'founder_invitation','founder_accepted','founder_refused']))
);
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.notifications TO authenticated;
CREATE POLICY fixture_notifications_own ON public.notifications FOR SELECT TO authenticated USING (user_id=public.acting_uid());
CREATE TABLE public.posts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES public.profiles(id),
 kind text NOT NULL DEFAULT 'photo', caption text, visibility text NOT NULL DEFAULT 'public',
 comments_policy text NOT NULL DEFAULT 'everyone', hashtags text[] NOT NULL DEFAULT '{}',
 tagged_usernames text[] NOT NULL DEFAULT '{}', photo_tags text[] NOT NULL DEFAULT '{}'::text[], media_url text, media_path text,
 created_at timestamptz DEFAULT now()
);
GRANT INSERT (photo_tags) ON public.posts TO authenticated;
GRANT UPDATE (photo_tags) ON public.posts TO authenticated;
CREATE TABLE public.mentions (
 post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
 mentioned_user_id uuid NOT NULL REFERENCES public.profiles(id), mentioned_by uuid NOT NULL,
 username text NOT NULL, PRIMARY KEY(post_id,mentioned_user_id)
);
ALTER TABLE public.mentions ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.mentions TO authenticated;
CREATE POLICY "mentions readable parties" ON public.mentions FOR SELECT TO authenticated
 USING (mentioned_user_id=public.acting_uid() OR mentioned_by=public.acting_uid());
CREATE OR REPLACE FUNCTION public.posts_mentions_trg() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uname text; target uuid; inserted boolean;
BEGIN
 IF NEW.caption IS NULL OR NEW.caption='' THEN RETURN NEW; END IF;
 FOR uname IN SELECT DISTINCT lower(m[1]) FROM regexp_matches(NEW.caption,'@([A-Za-z0-9_.]{2,30})','g') AS m LOOP
  SELECT id INTO target FROM public.profiles WHERE lower(username)=uname;
  IF target IS NULL OR target=NEW.user_id THEN CONTINUE; END IF;
  IF public.is_blocked_between(NEW.user_id,target) THEN CONTINUE; END IF;
  inserted:=false;
  INSERT INTO public.mentions(post_id,mentioned_user_id,mentioned_by,username)
  VALUES(NEW.id,target,NEW.user_id,uname) ON CONFLICT(post_id,mentioned_user_id) DO NOTHING RETURNING true INTO inserted;
  IF coalesce(inserted,false) AND NOT public.is_blocked_between(NEW.user_id,target)
     AND coalesce((SELECT notify_mentions FROM public.private_profiles WHERE id=target),true) THEN
   INSERT INTO public.notifications(user_id,actor_id,kind,post_id,body)
   VALUES(target,NEW.user_id,'mention',NEW.id,'@'||uname);
  END IF;
 END LOOP;
 RETURN NEW;
END $$;
CREATE TRIGGER posts_mentions_trg AFTER INSERT OR UPDATE OF caption ON public.posts
 FOR EACH ROW EXECUTE FUNCTION public.posts_mentions_trg();
CREATE TABLE public.close_friends(owner_id uuid NOT NULL, friend_id uuid NOT NULL, PRIMARY KEY(owner_id,friend_id));
CREATE TABLE public.stories (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES public.profiles(id),
 kind text NOT NULL DEFAULT 'photo', visibility text NOT NULL DEFAULT 'public', media_url text,
 media_path text, duration_seconds real, expires_at timestamptz NOT NULL DEFAULT (now()+interval '24 hours'),
 music_url text, music_path text, music_title text, music_start real DEFAULT 0,
 music_volume real DEFAULT 1, original_volume real DEFAULT 1, clip_start real DEFAULT 0,
 created_at timestamptz DEFAULT now(),
 CONSTRAINT stories_music_check CHECK (
   (music_url IS NULL OR music_url ~ '^https://')
   AND (music_path IS NULL OR split_part(music_path, '/', 1)=user_id::text)
   AND (music_title IS NULL OR char_length(music_title)<=80)
   AND music_start>=0 AND music_volume BETWEEN 0 AND 1 AND original_volume BETWEEN 0 AND 1
   AND (duration_seconds IS NULL OR duration_seconds BETWEEN 1 AND 60)
   AND (clip_start IS NULL OR clip_start>=0)
 )
);
CREATE TABLE public.story_replies (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), story_id uuid NOT NULL REFERENCES public.stories(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 body text NOT NULL CHECK(length(btrim(body)) BETWEEN 1 AND 500), created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX story_replies_story_idx ON public.story_replies(story_id,created_at DESC);
CREATE INDEX story_replies_user_idx ON public.story_replies(user_id,created_at DESC);
ALTER TABLE public.story_replies ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.story_replies FROM anon,authenticated;
GRANT SELECT,INSERT,DELETE ON public.story_replies TO authenticated;
CREATE POLICY "story replies read" ON public.story_replies FOR SELECT TO authenticated
 USING(user_id=(SELECT public.acting_uid()) OR EXISTS(SELECT 1 FROM public.stories s WHERE s.id=story_replies.story_id AND s.user_id=(SELECT public.acting_uid())));
CREATE POLICY "story replies insert" ON public.story_replies FOR INSERT TO authenticated
 WITH CHECK(user_id=(SELECT public.acting_uid()) AND EXISTS(SELECT 1 FROM public.stories s WHERE s.id=story_replies.story_id AND s.expires_at>now()));
CREATE POLICY "story replies delete" ON public.story_replies FOR DELETE TO authenticated USING(user_id=(SELECT public.acting_uid()));
INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
 ('51000000-0000-4000-8000-000000000011','authenticated','authenticated','legacy-story-owner@fixture.invalid',now()),
 ('51000000-0000-4000-8000-000000000012','authenticated','authenticated','legacy-story-author@fixture.invalid',now());
INSERT INTO public.stories(id,user_id,kind,visibility,media_url) VALUES
 ('52000000-0000-4000-8000-000000000011','51000000-0000-4000-8000-000000000011','photo','public','https://fixture.invalid/legacy-reply.jpg');
INSERT INTO public.story_replies(id,story_id,user_id,body) VALUES
 ('53000000-0000-4000-8000-000000000011','52000000-0000-4000-8000-000000000011','51000000-0000-4000-8000-000000000012','pre-Build-51 legacy reply');
CREATE TABLE public.conversations (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), kind text NOT NULL DEFAULT 'direct', created_by uuid,
 last_message_at timestamptz DEFAULT now(), last_message_preview text DEFAULT ''
);
CREATE TABLE public.conversation_members (
 conversation_id uuid NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE, role text DEFAULT 'member',
 PRIMARY KEY(conversation_id,user_id)
);
CREATE OR REPLACE FUNCTION public.is_conversation_member(p_conversation uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS (SELECT 1 FROM public.conversation_members WHERE conversation_id=p_conversation AND user_id=public.acting_uid())
$$;
CREATE TABLE public.messages (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), conversation_id uuid NOT NULL REFERENCES public.conversations(id),
 sender_id uuid NOT NULL REFERENCES public.profiles(id), body text NOT NULL DEFAULT '', media_url text,
 media_path text, media_bucket text, media_kind text, media_thumb_path text, media_duration real,
 shared_post_id uuid, created_at timestamptz NOT NULL DEFAULT now(), retracted_at timestamptz
);
CREATE TABLE public.comments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES public.profiles(id), parent_id uuid REFERENCES public.comments(id) ON DELETE CASCADE,
 body text NOT NULL, edited_at timestamptz, like_count integer DEFAULT 0, created_at timestamptz DEFAULT now()
);
CREATE OR REPLACE FUNCTION public.fixture_comment_notification() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE post_owner uuid;
BEGIN
 SELECT user_id INTO post_owner FROM public.posts WHERE id=NEW.post_id;
 IF post_owner IS NOT NULL AND post_owner<>NEW.user_id
    AND coalesce((SELECT notify_comments FROM public.private_profiles WHERE id=post_owner),true) THEN
   INSERT INTO public.notifications(user_id,actor_id,kind,post_id,body)
   VALUES(post_owner,NEW.user_id,'comment',NEW.post_id,left(NEW.body,160));
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER fixture_comment_notification AFTER INSERT ON public.comments FOR EACH ROW EXECUTE FUNCTION public.fixture_comment_notification();
CREATE TABLE public.game_matches (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), game text NOT NULL, host_id uuid NOT NULL, guest_id uuid NOT NULL,
 status text NOT NULL DEFAULT 'active', state jsonb NOT NULL DEFAULT '{}'::jsonb, turn_id uuid,
 move_count integer NOT NULL DEFAULT 0, winner_id uuid, end_reason text,
 created_at timestamptz NOT NULL DEFAULT now(), last_move_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.game_rooms (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), game text NOT NULL, host_id uuid NOT NULL,
 status text NOT NULL DEFAULT 'active', max_players integer NOT NULL DEFAULT 2, state jsonb NOT NULL DEFAULT '{}'::jsonb,
 settings jsonb NOT NULL DEFAULT '{}'::jsonb, winner_id uuid, end_reason text,
 created_at timestamptz NOT NULL DEFAULT now(), started_at timestamptz, last_move_at timestamptz NOT NULL DEFAULT now(), version integer NOT NULL DEFAULT 0
);
CREATE TABLE public.game_room_players (
 room_id uuid NOT NULL REFERENCES public.game_rooms(id) ON DELETE CASCADE, user_id uuid NOT NULL,
 seat integer NOT NULL, status text NOT NULL, score numeric DEFAULT 0, joined_at timestamptz DEFAULT now(),
 PRIMARY KEY(room_id,user_id)
);
CREATE TABLE public.game_room_secrets (
 room_id uuid PRIMARY KEY REFERENCES public.game_rooms(id) ON DELETE CASCADE, data jsonb NOT NULL DEFAULT '{}'::jsonb
);
ALTER TABLE public.game_room_secrets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.game_room_secrets FROM anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.game_room_secrets TO service_role;
CREATE TABLE public.game_room_private (
 room_id uuid NOT NULL REFERENCES public.game_rooms(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 data jsonb NOT NULL DEFAULT '{}'::jsonb, updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(room_id,user_id)
);
ALTER TABLE public.game_room_private ENABLE ROW LEVEL SECURITY;
CREATE POLICY game_room_private_own ON public.game_room_private FOR SELECT TO authenticated USING(user_id=auth.uid());
REVOKE ALL ON public.game_room_private FROM anon,authenticated;
GRANT SELECT ON public.game_room_private TO authenticated;
GRANT ALL ON public.game_room_private TO service_role;
CREATE SCHEMA IF NOT EXISTS storage;
CREATE TABLE storage.objects (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), bucket_id text NOT NULL, name text NOT NULL UNIQUE
);
CREATE OR REPLACE FUNCTION storage.foldername(name text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$
 SELECT string_to_array(name, '/')
$$;
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA public,auth,storage TO anon,authenticated,service_role;
GRANT SELECT,INSERT,UPDATE,DELETE ON ALL TABLES IN SCHEMA public TO authenticated,service_role;
REVOKE UPDATE ON public.posts FROM authenticated;
GRANT UPDATE (photo_tags) ON public.posts TO authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON storage.objects TO authenticated,service_role;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversation_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.comments ENABLE ROW LEVEL SECURITY;
CREATE POLICY fixture_profiles_read ON public.profiles FOR SELECT TO authenticated USING (true);
CREATE POLICY fixture_profiles_update_self ON public.profiles FOR UPDATE TO authenticated USING (id=auth.uid()) WITH CHECK (id=auth.uid());
CREATE POLICY fixture_posts_insert ON public.posts FOR INSERT TO authenticated WITH CHECK (user_id=auth.uid());
CREATE POLICY fixture_posts_read ON public.posts FOR SELECT TO authenticated USING (true);
CREATE POLICY "posts update own" ON public.posts FOR UPDATE TO authenticated USING (user_id=auth.uid()) WITH CHECK (user_id=auth.uid());
CREATE POLICY fixture_stories_insert ON public.stories FOR INSERT TO authenticated WITH CHECK (user_id=auth.uid());
CREATE POLICY fixture_stories_read ON public.stories FOR SELECT TO authenticated USING (
 user_id=auth.uid() OR (expires_at>now() AND public.can_view_content(user_id,visibility))
);
CREATE POLICY "conv member read" ON public.conversations FOR SELECT TO authenticated USING (public.is_conversation_member(id));
CREATE POLICY fixture_members_read ON public.conversation_members FOR SELECT TO authenticated USING (public.is_conversation_member(conversation_id));
CREATE POLICY "messages member read" ON public.messages FOR SELECT TO authenticated USING (public.is_conversation_member(conversation_id));
CREATE POLICY fixture_messages_insert ON public.messages FOR INSERT TO authenticated WITH CHECK (sender_id=auth.uid() AND public.is_conversation_member(conversation_id));
CREATE POLICY fixture_comments_insert ON public.comments FOR INSERT TO authenticated WITH CHECK (user_id=auth.uid());
CREATE POLICY fixture_comments_read ON public.comments FOR SELECT TO authenticated USING (true);
CREATE POLICY "comments delete own" ON public.comments FOR DELETE TO authenticated
 USING (user_id=auth.uid() OR EXISTS (SELECT 1 FROM public.posts p WHERE p.id=comments.post_id AND p.user_id=auth.uid()));
CREATE POLICY "fixture private media owner read" ON storage.objects FOR SELECT TO authenticated
 USING (bucket_id='private-media' AND (storage.foldername(name))[1]=auth.uid()::text);
CREATE POLICY "fixture private media delete own" ON storage.objects FOR DELETE TO authenticated
 USING (bucket_id='private-media' AND (storage.foldername(name))[1]=auth.uid()::text);
GRANT EXECUTE ON FUNCTION public.acting_uid(),public.is_blocked_between(uuid,uuid),public.can_view_content(uuid,text),public.is_conversation_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION auth.uid(),auth.jwt() TO authenticated;
-- Restore the audited grants after the broad fixture grants above: Quiz secrets are service-only;
-- game_room_private is readable solely through its per-user RLS policy.
REVOKE ALL ON public.game_room_secrets FROM anon,authenticated;
GRANT ALL ON public.game_room_secrets TO service_role;
REVOKE ALL ON public.game_room_private FROM anon,authenticated;
GRANT SELECT ON public.game_room_private TO authenticated;
GRANT ALL ON public.game_room_private TO service_role;
