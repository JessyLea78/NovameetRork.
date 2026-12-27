-- PROPOSED VERSIONED MIGRATION 58_post_voice_comments: Build 52 compatibility/features.
-- Additive only; not yet applied to any Supabase project.
-- Target baseline is repository migrations through 55; verify against the exact
-- Primary project migration history and schema before any production application.
-- Local PostgreSQL 17 regression suite: ci/local-pg/test_build51_drafts.sh.
-- UNNUMBERED BUILD 51 DRAFT — voice comments for classic posts (not Stories).
-- Review against the exact deployed schema and run only on an isolated local Postgres first.
BEGIN;
DO $preflight$
BEGIN
  IF to_regclass('public.comments') IS NULL OR to_regclass('public.posts') IS NULL THEN
    RAISE EXCEPTION 'build51 voice comments baseline tables are missing';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'comments'
       AND column_name IN ('media_path','media_bucket','media_duration')
  ) THEN
    RAISE EXCEPTION 'build51 voice comments: media columns already exist; audit before applying';
  END IF;
  IF to_regprocedure('public.can_read_post_comment_audio(text)') IS NOT NULL
     OR to_regprocedure('public.can_delete_post_comment_audio(text)') IS NOT NULL THEN
    RAISE EXCEPTION 'build51 voice comment function collision; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
             AND policyname IN ('private post comment audio read','private post comment audio delete')) THEN
    RAISE EXCEPTION 'build51 voice comment Storage policy collision; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.comments'::regclass
             AND conname IN ('comments_voice_media_owner_check','comments_voice_media_shape_check',
                             'comments_voice_content_check')) THEN
    RAISE EXCEPTION 'build51 voice comment constraint collision; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM public.comments WHERE body IS NULL OR btrim(body)=''
             OR char_length(btrim(body))>1000) THEN
    RAISE EXCEPTION 'existing comments include empty/oversize text; review rows before adding the audio-or-text invariant';
  END IF;
END;
$preflight$;

ALTER TABLE public.comments
  ADD COLUMN media_path text,
  ADD COLUMN media_bucket text,
  ADD COLUMN media_duration real;
ALTER TABLE public.comments
  ADD CONSTRAINT comments_voice_media_owner_check
    CHECK (media_path IS NULL OR split_part(media_path, '/', 1) = user_id::text),
  ADD CONSTRAINT comments_voice_media_shape_check
    CHECK (
      (media_path IS NULL AND media_bucket IS NULL AND media_duration IS NULL)
      OR (media_path IS NOT NULL AND media_bucket = 'private-media'
          AND media_duration IS NOT NULL AND media_duration BETWEEN 0.5 AND 60)
    ),
  ADD CONSTRAINT comments_voice_content_check
    CHECK (char_length(btrim(body)) BETWEEN 1 AND 1000
       OR (char_length(btrim(body))=0 AND media_path IS NOT NULL));
GRANT INSERT (media_path, media_bucket, media_duration) ON public.comments TO authenticated;

-- Storage SELECT helper: a path is readable only while the matching comment belongs
-- to a post the current account is allowed to see. The private object remains owner-writable.
CREATE FUNCTION public.can_read_post_comment_audio(p_path text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.comments c
      JOIN public.posts p ON p.id = c.post_id
     WHERE c.media_bucket = 'private-media'
       AND c.media_path = p_path
       AND (
         p.user_id = (SELECT public.acting_uid())
         OR (p.visibility = 'close_friends'
             AND EXISTS (SELECT 1 FROM public.close_friends cf
                          WHERE cf.owner_id = p.user_id AND cf.friend_id = (SELECT public.acting_uid()))
             AND NOT public.is_blocked_between(p.user_id, (SELECT public.acting_uid())))
         OR (p.visibility <> 'close_friends'
             AND public.can_view_content(p.user_id, p.visibility))
       )
       AND NOT public.is_blocked_between(c.user_id, (SELECT public.acting_uid()))
  );
$$;
REVOKE ALL ON FUNCTION public.can_read_post_comment_audio(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_read_post_comment_audio(text) TO authenticated;
CREATE POLICY "private post comment audio read" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'private-media' AND public.can_read_post_comment_audio(name));

-- Let the post owner moderate/delete a comment's private object too. The path must still
-- resolve to an audio row on a post they own; this does not grant access to other DM/media files.
CREATE FUNCTION public.can_delete_post_comment_audio(p_path text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.comments c JOIN public.posts p ON p.id=c.post_id
     WHERE c.media_bucket='private-media' AND c.media_path=p_path
       AND p.user_id=(SELECT public.acting_uid())
  );
$$;
REVOKE ALL ON FUNCTION public.can_delete_post_comment_audio(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_delete_post_comment_audio(text) TO authenticated;
CREATE POLICY "private post comment audio delete" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id='private-media' AND public.can_delete_post_comment_audio(name));

COMMIT;
