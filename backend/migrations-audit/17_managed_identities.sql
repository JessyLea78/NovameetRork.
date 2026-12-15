-- 2026-12-15 — One sign-in, 13 official profiles (OWNER + 12 editorial identities), real per-profile stats.
-- Additive and reversible: original policy and function definitions are saved in public._acting_backup.
-- No existing row is deleted. Rollback block at the end.
BEGIN;

-- ---------- 1. Profiles that are not Auth accounts (editorial, managed by OWNER) ----------
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS managed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_editorial boolean NOT NULL DEFAULT false;
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_id_fkey;

-- Keeps the old "delete auth user => delete profile" behaviour.
CREATE OR REPLACE FUNCTION public.on_auth_user_deleted() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN DELETE FROM public.profiles WHERE id = OLD.id AND NOT is_editorial; RETURN OLD; END $$;
DROP TRIGGER IF EXISTS on_auth_user_deleted ON auth.users;
CREATE TRIGGER on_auth_user_deleted AFTER DELETE ON auth.users FOR EACH ROW EXECUTE FUNCTION public.on_auth_user_deleted();

-- A profile is either an Auth account or an editorial identity with a manager. Clients cannot flip these columns.
CREATE OR REPLACE FUNCTION public.profiles_identity_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.is_editorial THEN
      IF NEW.managed_by IS NULL OR NOT EXISTS (SELECT 1 FROM app_roles WHERE user_id = NEW.managed_by AND role = 'owner') THEN
        RAISE EXCEPTION 'editorial_needs_owner' USING ERRCODE = '42501'; END IF;
      IF coalesce(auth.role(),'') NOT IN ('service_role','') AND current_setting('nova.editorial_ok', true) IS DISTINCT FROM 'on' THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    ELSE
      NEW.managed_by := NULL;
      IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = NEW.id) THEN RAISE EXCEPTION 'profile_without_account' USING ERRCODE = '23503'; END IF;
    END IF;
  ELSE
    IF coalesce(auth.role(),'') NOT IN ('service_role','') THEN
      NEW.is_editorial := OLD.is_editorial; NEW.managed_by := OLD.managed_by;
    END IF;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS profiles_identity_guard ON public.profiles;
CREATE TRIGGER profiles_identity_guard BEFORE INSERT OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.profiles_identity_guard();

-- ---------- 2. Acting identity ----------
-- Header x-nova-acting-as is honoured only for OWNER, in an aal2 (TOTP) session, for a profile they manage.
CREATE OR REPLACE FUNCTION public.acting_uid() RETURNS uuid
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE h text; a uuid; me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN RETURN NULL; END IF;
  BEGIN h := current_setting('request.headers', true)::json ->> 'x-nova-acting-as'; EXCEPTION WHEN others THEN h := NULL; END;
  IF h IS NULL OR h = '' THEN RETURN me; END IF;
  BEGIN a := h::uuid; EXCEPTION WHEN others THEN RAISE EXCEPTION 'acting_forbidden' USING ERRCODE = '42501'; END;
  IF a = me THEN RETURN me; END IF;
  IF coalesce(auth.jwt() ->> 'aal','') = 'aal2'
     AND EXISTS (SELECT 1 FROM app_roles WHERE user_id = me AND role = 'owner')
     AND EXISTS (SELECT 1 FROM profiles WHERE id = a AND is_editorial AND managed_by = me) THEN
    RETURN a;
  END IF;
  RAISE EXCEPTION 'acting_forbidden' USING ERRCODE = '42501';
END $$;
GRANT EXECUTE ON FUNCTION public.acting_uid() TO authenticated;

-- ---------- 3. Rewrite content policies and helpers to the acting identity (originals saved) ----------
CREATE TABLE IF NOT EXISTS public._acting_backup (kind text, schema_name text, table_name text, name text, cmd text, qual text, with_check text, def text, saved_at timestamptz DEFAULT now());
ALTER TABLE public._acting_backup ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public._acting_backup FROM anon, authenticated;

DO $do$
DECLARE r record; q text; w text; stmt text;
BEGIN
  FOR r IN
    SELECT schemaname, tablename, policyname, cmd, qual, with_check FROM pg_policies
    WHERE schemaname IN ('public','storage')
      AND coalesce(qual,'') || coalesce(with_check,'') LIKE '%auth.uid()%'
      AND tablename NOT IN ('app_roles','founder_invitations','feature_flags','login_history','referrals','nova_coin_ledger',
        'certification_requests','certification_access_log','editorial_profiles','editorial_posts','push_tokens','calls','call_signals',
        'game_matches','game_room_players','game_room_private','game_room_secrets','game_rooms','game_rps_picks','game_scores','user_presence','private_profiles')
  LOOP
    INSERT INTO public._acting_backup(kind, schema_name, table_name, name, cmd, qual, with_check)
      VALUES ('policy', r.schemaname, r.tablename, r.policyname, r.cmd, r.qual, r.with_check);
    q := replace(r.qual, 'auth.uid()', '( SELECT public.acting_uid())');
    w := replace(r.with_check, 'auth.uid()', '( SELECT public.acting_uid())');
    stmt := format('ALTER POLICY %I ON %I.%I', r.policyname, r.schemaname, r.tablename);
    IF q IS NOT NULL THEN stmt := stmt || ' USING (' || q || ')'; END IF;
    IF w IS NOT NULL THEN stmt := stmt || ' WITH CHECK (' || w || ')'; END IF;
    EXECUTE stmt;
  END LOOP;

  FOR r IN
    SELECT p.oid, p.proname, pg_get_functiondef(p.oid) d FROM pg_proc p
    WHERE p.pronamespace = 'public'::regnamespace
      AND p.proname IN ('can_view_content','is_conversation_member','get_or_create_direct_conversation','record_post_view')
  LOOP
    INSERT INTO public._acting_backup(kind, schema_name, name, def) VALUES ('function', 'public', r.proname, r.d);
    EXECUTE replace(r.d, 'auth.uid()', 'public.acting_uid()');
  END LOOP;
END $do$;

-- Columns that default to the signed-in user follow the acting identity.
DO $do$
DECLARE r record;
BEGIN
  FOR r IN SELECT table_name, column_name FROM information_schema.columns
    WHERE table_schema='public' AND column_default = 'auth.uid()'
      AND table_name IN ('posts','likes','saves','comments','comment_likes','stories','story_reactions','follows','blocks','reports','messages','notifications','user_sounds')
  LOOP
    INSERT INTO public._acting_backup(kind, schema_name, table_name, name, def) VALUES ('default','public', r.table_name, r.column_name, 'auth.uid()');
    EXECUTE format('ALTER TABLE public.%I ALTER COLUMN %I SET DEFAULT public.acting_uid()', r.table_name, r.column_name);
  END LOOP;
END $do$;

-- ---------- 4. Licensed content metadata on posts ----------
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS source_url text;
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS license text;
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS publish_at timestamptz;
CREATE INDEX IF NOT EXISTS posts_publish_at_idx ON public.posts(publish_at) WHERE publish_at IS NOT NULL;
ALTER TABLE public.editorial_profiles ADD COLUMN IF NOT EXISTS profile_id uuid UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE;

-- ---------- 5. Real stats ----------
CREATE TABLE IF NOT EXISTS public.profile_visits (
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  viewer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  day date NOT NULL DEFAULT current_date,
  PRIMARY KEY (profile_id, viewer_id, day)
);
CREATE TABLE IF NOT EXISTS public.post_shares (
  post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  day date NOT NULL DEFAULT current_date,
  PRIMARY KEY (post_id, user_id, day)
);
CREATE TABLE IF NOT EXISTS public.post_view_days (
  post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  day date NOT NULL DEFAULT current_date,
  views integer NOT NULL DEFAULT 0,
  PRIMARY KEY (post_id, day)
);
ALTER TABLE public.profile_visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.post_shares ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.post_view_days ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.profile_visits, public.post_shares, public.post_view_days FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.record_profile_visit(p_profile uuid) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $$
  INSERT INTO profile_visits(profile_id, viewer_id)
  SELECT p_profile, public.acting_uid() WHERE public.acting_uid() IS NOT NULL AND public.acting_uid() <> p_profile
  ON CONFLICT DO NOTHING;
$$;
CREATE OR REPLACE FUNCTION public.record_post_share(p_post uuid) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $$
  INSERT INTO post_shares(post_id, user_id)
  SELECT p.id, public.acting_uid() FROM posts p WHERE p.id = p_post AND public.acting_uid() IS NOT NULL AND public.can_view_content(p.user_id, p.visibility)
  ON CONFLICT DO NOTHING;
$$;
-- Daily view buckets alongside the existing counter.
CREATE OR REPLACE FUNCTION public.track_post_view_day() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF NEW.view_count > OLD.view_count THEN
    INSERT INTO post_view_days(post_id, views) VALUES (NEW.id, NEW.view_count - OLD.view_count)
    ON CONFLICT (post_id, day) DO UPDATE SET views = post_view_days.views + EXCLUDED.views;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS posts_track_view_day ON public.posts;
CREATE TRIGGER posts_track_view_day AFTER UPDATE OF view_count ON public.posts FOR EACH ROW EXECUTE FUNCTION public.track_post_view_day();

-- Stats of one profile over p_days (1, 7, 30). Readable by the profile itself (acting) or OWNER for managed ones.
CREATE OR REPLACE FUNCTION public.profile_stats(p_profile uuid, p_days integer DEFAULT 30) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE since date := current_date - greatest(p_days,1) + 1; res jsonb;
BEGIN
  IF NOT (p_profile = public.acting_uid()
     OR (public.is_owner(auth.uid()) AND EXISTS (SELECT 1 FROM profiles WHERE id = p_profile AND managed_by = auth.uid()))) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT jsonb_build_object(
    'post_views', coalesce((SELECT sum(v.views) FROM post_view_days v JOIN posts p ON p.id=v.post_id WHERE p.user_id=p_profile AND p.kind<>'video' AND v.day>=since),0),
    'video_views', coalesce((SELECT sum(v.views) FROM post_view_days v JOIN posts p ON p.id=v.post_id WHERE p.user_id=p_profile AND p.kind='video' AND v.day>=since),0),
    'profile_visits', (SELECT count(*) FROM profile_visits WHERE profile_id=p_profile AND day>=since),
    'followers', (SELECT count(*) FROM follows WHERE following_id=p_profile),
    'following', (SELECT count(*) FROM follows WHERE follower_id=p_profile),
    'new_followers', (SELECT count(*) FROM follows WHERE following_id=p_profile AND created_at>=since),
    'likes', (SELECT count(*) FROM likes l JOIN posts p ON p.id=l.post_id WHERE p.user_id=p_profile AND l.created_at>=since),
    'comments', (SELECT count(*) FROM comments c JOIN posts p ON p.id=c.post_id WHERE p.user_id=p_profile AND c.created_at>=since),
    'shares', (SELECT count(*) FROM post_shares s JOIN posts p ON p.id=s.post_id WHERE p.user_id=p_profile AND s.day>=since),
    'posts', (SELECT count(*) FROM posts WHERE user_id=p_profile),
    'top_posts', coalesce((SELECT jsonb_agg(t) FROM (SELECT id, kind, left(coalesce(caption,''),80) caption, view_count, like_count, comment_count
        FROM posts WHERE user_id=p_profile ORDER BY like_count+comment_count DESC, view_count DESC LIMIT 5) t), '[]'::jsonb)
  ) INTO res;
  RETURN res;
END $$;

-- ---------- 6. Identities of the signed-in person ----------
CREATE OR REPLACE FUNCTION public.my_identities() RETURNS TABLE(id uuid, username text, display_name text, avatar_url text, is_editorial boolean, unread integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT p.id, p.username, p.display_name, p.avatar_url, p.is_editorial,
    (SELECT count(*)::int FROM notifications n WHERE n.user_id = p.id AND coalesce(n.read, false) = false)
  FROM profiles p
  WHERE p.id = auth.uid() OR (p.managed_by = auth.uid() AND p.is_editorial AND public.is_owner(auth.uid()))
  ORDER BY p.is_editorial, p.username;
$$;

CREATE OR REPLACE FUNCTION public.create_editorial_profile(p_username text, p_display text, p_bio text, p_avatar text DEFAULT NULL) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE nid uuid := gen_random_uuid();
BEGIN
  PERFORM assert_owner();
  PERFORM set_config('nova.editorial_ok', 'on', true);
  INSERT INTO profiles(id, username, display_name, bio, avatar_url, is_editorial, managed_by) VALUES (nid, lower(p_username), p_display, p_bio, p_avatar, true, auth.uid());
  INSERT INTO editorial_profiles(handle, display_name, bio, avatar_url, profile_id) VALUES (lower(p_username), p_display, p_bio, p_avatar, nid)
    ON CONFLICT (handle) DO UPDATE SET profile_id = EXCLUDED.profile_id;
  RETURN nid;
END $$;

REVOKE ALL ON FUNCTION public.record_profile_visit(uuid), public.record_post_share(uuid), public.profile_stats(uuid,integer),
  public.my_identities(), public.create_editorial_profile(text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_profile_visit(uuid), public.record_post_share(uuid), public.profile_stats(uuid,integer),
  public.my_identities(), public.create_editorial_profile(text,text,text,text) TO authenticated;

-- Scheduled editorial posts stay hidden from others until publish_at.
DROP POLICY IF EXISTS "posts scheduled hidden" ON public.posts;
CREATE POLICY "posts scheduled hidden" ON public.posts AS RESTRICTIVE FOR SELECT TO authenticated
  USING (publish_at IS NULL OR publish_at <= now() OR user_id = ( SELECT public.acting_uid()));

COMMIT;

-- ROLLBACK (manual):
-- 1. Restore policies: for each row of public._acting_backup where kind='policy', ALTER POLICY name ON schema.table USING (qual) WITH CHECK (with_check).
-- 2. Restore functions: EXECUTE def for kind='function'; restore defaults: ALTER COLUMN ... SET DEFAULT auth.uid() for kind='default'.
-- 3. DROP POLICY "posts scheduled hidden" ON posts; DROP TRIGGER posts_track_view_day ON posts; DROP TRIGGER profiles_identity_guard ON profiles;
--    DROP TRIGGER on_auth_user_deleted ON auth.users; DROP TABLE profile_visits, post_shares, post_view_days;
--    DROP FUNCTION acting_uid, my_identities, create_editorial_profile, profile_stats, record_profile_visit, record_post_share;
-- 4. Editorial profiles (is_editorial) must be removed before: ALTER TABLE profiles ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE NOT VALID;
