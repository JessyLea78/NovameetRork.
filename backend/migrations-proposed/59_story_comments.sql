-- PROPOSED VERSIONED MIGRATION 59_story_comments: Build 52 compatibility/features.
-- Additive only; not yet applied to any Supabase project.
-- Target baseline is repository migrations through 55; verify against the exact
-- Primary project migration history and schema before any production application.
-- Local PostgreSQL 17 regression suite: ci/local-pg/test_build51_drafts.sh.
-- UNNUMBERED BUILD 51 DRAFT — distinct public Story comments (text + private audio).
-- Keep this separate from Story replies: replies go to the exact DM; comments are visible
-- only to accounts allowed to view that active Story and its discussion.
BEGIN;
DO $preflight$
DECLARE
  kind_definition text;
BEGIN
  IF to_regclass('public.story_comments') IS NOT NULL THEN
    RAISE EXCEPTION 'build51 Story comments table already exists; audit before applying';
  END IF;
  IF to_regclass('public.notifications') IS NULL
     OR to_regprocedure('public.can_view_story_discussion(uuid)') IS NOT NULL
     OR to_regprocedure('public.can_read_story_comment_audio(text)') IS NOT NULL
     OR to_regprocedure('public.notify_story_comment()') IS NOT NULL THEN
    RAISE EXCEPTION 'build51 Story comment object collision or baseline missing; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public'
             AND table_name='notifications' AND column_name IN ('story_id','story_comment_id')) THEN
    RAISE EXCEPTION 'build51 Story notification columns already exist; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
             AND policyname='private Story comment audio read') THEN
    RAISE EXCEPTION 'build51 Story comment Storage policy collision; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE NOT tgisinternal AND tgname='story_comments_notify') THEN
    RAISE EXCEPTION 'build51 Story comment trigger collision; audit before applying';
  END IF;
  IF to_regclass('public.story_comments_story_time_idx') IS NOT NULL
     OR to_regclass('public.story_comments_user_time_idx') IS NOT NULL
     OR to_regclass('public.notifications_story_comment_idx') IS NOT NULL THEN
    RAISE EXCEPTION 'build51 Story comment index collision; audit before applying';
  END IF;
  SELECT pg_get_constraintdef(c.oid) INTO kind_definition
    FROM pg_constraint c
   WHERE c.conrelid='public.notifications'::regclass
     AND c.conname='notifications_kind_check' AND c.contype='c';
  IF kind_definition IS NULL OR position('kind' IN lower(kind_definition))=0 THEN
    RAISE EXCEPTION 'notifications_kind_check is missing or incompatible; inspect the deployed constraint';
  END IF;
END;
$preflight$;

-- Add the new kind to the exact deployed allow-list. Keep every pre-existing kind intact.
DO $notification_kind$
DECLARE
  existing_values text[];
  allowed_values text[];
  constraint_definition text;
  array_match text[];
BEGIN
  SELECT pg_get_constraintdef(c.oid) INTO constraint_definition
    FROM pg_constraint c
   WHERE c.conrelid='public.notifications'::regclass
     AND c.conname='notifications_kind_check';
  IF constraint_definition IS NULL THEN
    RAISE EXCEPTION 'notifications_kind_check disappeared; aborting without replacing it';
  END IF;
  -- PostgreSQL normalizes ARRAY['a',...] checks to a single text-array literal such as
  -- '{a,b}'::text[]. Parse that canonical form; also support the inline ARRAY[...] form.
  array_match := regexp_match(constraint_definition, '''\{([^}]*)\}''::text\[\]');
  IF array_match IS NOT NULL THEN
    existing_values := string_to_array(array_match[1], ',');
  ELSE
    SELECT ARRAY(
      SELECT DISTINCT captures[1]
        FROM regexp_matches(constraint_definition, '''([^'']+)''', 'g') AS matches(captures)
       ORDER BY captures[1]
    ) INTO existing_values;
  END IF;
  IF existing_values IS NULL OR cardinality(existing_values)=0
     OR EXISTS (SELECT 1 FROM unnest(existing_values) AS v(value) WHERE value='') THEN
    RAISE EXCEPTION 'could not read notifications_kind_check allowed values; aborting without replacing it';
  END IF;
  IF 'story_comment'=ANY(existing_values) THEN
    RAISE EXCEPTION 'story_comment is already allowed; audit before reapplying this draft';
  END IF;
  SELECT ARRAY(SELECT DISTINCT value FROM unnest(existing_values || ARRAY['story_comment']) AS kinds(value) ORDER BY value)
    INTO allowed_values;
  ALTER TABLE public.notifications DROP CONSTRAINT notifications_kind_check;
  EXECUTE format(
    'ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check CHECK (kind = ANY (%L::text[]))',
    allowed_values);
END;
$notification_kind$;

CREATE TABLE public.story_comments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  story_id uuid NOT NULL REFERENCES public.stories(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  body text NOT NULL DEFAULT '',
  media_path text,
  media_bucket text,
  media_duration real,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT story_comments_text_or_audio_check CHECK (
    char_length(btrim(body)) BETWEEN 1 AND 1000
    OR (char_length(btrim(body))=0 AND media_path IS NOT NULL)
  ),
  CONSTRAINT story_comments_audio_owner_check
    CHECK (media_path IS NULL OR split_part(media_path, '/', 1) = user_id::text),
  CONSTRAINT story_comments_audio_shape_check CHECK (
    (media_path IS NULL AND media_bucket IS NULL AND media_duration IS NULL)
    OR (media_path IS NOT NULL AND media_bucket = 'private-media'
        AND media_duration IS NOT NULL AND media_duration BETWEEN 0.5 AND 60)
  )
);
CREATE INDEX story_comments_story_time_idx ON public.story_comments(story_id, created_at, id);
CREATE INDEX story_comments_user_time_idx ON public.story_comments(user_id, created_at DESC);
ALTER TABLE public.story_comments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.story_comments FROM PUBLIC, anon, authenticated;
GRANT SELECT, DELETE ON public.story_comments TO authenticated;
GRANT INSERT (story_id, user_id, body, media_path, media_bucket, media_duration)
  ON public.story_comments TO authenticated;

CREATE FUNCTION public.can_view_story_discussion(p_story_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.stories s
     WHERE s.id = p_story_id
       AND NOT public.is_blocked_between(s.user_id, (SELECT public.acting_uid()))
       AND (s.user_id = (SELECT public.acting_uid()) OR (
         s.expires_at > pg_catalog.now() AND (
           (s.visibility = 'close_friends' AND EXISTS (
             SELECT 1 FROM public.close_friends cf
              WHERE cf.owner_id=s.user_id AND cf.friend_id=(SELECT public.acting_uid())))
           OR (s.visibility <> 'close_friends' AND public.can_view_content(s.user_id,s.visibility))
         )
       ))
  );
$$;
REVOKE ALL ON FUNCTION public.can_view_story_discussion(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_view_story_discussion(uuid) TO authenticated;

CREATE POLICY story_comments_read_visible ON public.story_comments FOR SELECT TO authenticated
  USING ((user_id=(SELECT public.acting_uid()) OR public.can_view_story_discussion(story_id))
         AND NOT public.is_blocked_between(user_id,(SELECT public.acting_uid())));
CREATE POLICY story_comments_insert_visible ON public.story_comments FOR INSERT TO authenticated
  WITH CHECK (user_id=(SELECT public.acting_uid())
    AND public.can_view_story_discussion(story_id)
    AND NOT public.is_blocked_between(
      (SELECT s.user_id FROM public.stories s WHERE s.id=story_comments.story_id),
      (SELECT public.acting_uid())));
CREATE POLICY story_comments_delete_own ON public.story_comments FOR DELETE TO authenticated
  USING (user_id=(SELECT public.acting_uid()));

-- The post-audio policy from the companion migration and this policy are additive. A Story
-- recording is readable only while its comment is visible; the author's own folder policy
-- remains the existing private-media exception.
CREATE FUNCTION public.can_read_story_comment_audio(p_path text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.story_comments c
     WHERE c.media_bucket='private-media' AND c.media_path=p_path
       AND (c.user_id=(SELECT public.acting_uid()) OR public.can_view_story_discussion(c.story_id))
       AND NOT public.is_blocked_between(c.user_id,(SELECT public.acting_uid()))
  );
$$;
REVOKE ALL ON FUNCTION public.can_read_story_comment_audio(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_read_story_comment_audio(text) TO authenticated;
CREATE POLICY "private Story comment audio read" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id='private-media' AND public.can_read_story_comment_audio(name));

-- In-app destination keys let a Story owner open the exact discussion from Notifications.
ALTER TABLE public.notifications
  ADD COLUMN story_id uuid REFERENCES public.stories(id) ON DELETE SET NULL,
  ADD COLUMN story_comment_id uuid REFERENCES public.story_comments(id) ON DELETE SET NULL;
CREATE INDEX notifications_story_comment_idx ON public.notifications(story_comment_id)
  WHERE story_comment_id IS NOT NULL;

CREATE FUNCTION public.notify_story_comment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE story_owner uuid;
BEGIN
  SELECT user_id INTO story_owner FROM public.stories WHERE id=NEW.story_id;
  IF story_owner IS NOT NULL AND story_owner<>NEW.user_id
     AND NOT public.is_blocked_between(story_owner,NEW.user_id)
     AND coalesce((SELECT notify_comments FROM public.private_profiles WHERE id=story_owner),true) THEN
    INSERT INTO public.notifications(user_id,actor_id,kind,story_id,story_comment_id,body)
    VALUES(story_owner,NEW.user_id,'story_comment',NEW.story_id,NEW.id,'a commenté votre story');
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.notify_story_comment() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER story_comments_notify AFTER INSERT ON public.story_comments
  FOR EACH ROW EXECUTE FUNCTION public.notify_story_comment();

DO $realtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime'
                     AND schemaname='public' AND tablename='story_comments') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.story_comments;
  END IF;
END;
$realtime$;
COMMIT;
