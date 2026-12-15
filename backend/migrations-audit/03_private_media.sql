-- 2026-11-08 audit fix #3: private media.
-- Post / story / direct-message files go to the PRIVATE bucket "private-media" and are read through
-- short-lived signed URLs. Signing is allowed only when the caller can see the post or story that
-- references the file (posts/stories RLS is evaluated inside the storage policy), is a member of the
-- conversation (DM files), or owns the file. Avatars and banners stay in the public "media" bucket.
-- Paths: <uid>/<uuid>.<ext> for posts and stories, <uid>/dm/<conversation>/<uuid>.<ext> for messages.

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('private-media', 'private-media', false, 104857600,
        ARRAY['image/jpeg', 'image/png', 'image/heic', 'video/quicktime', 'video/mp4'])
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS media_bucket text NOT NULL DEFAULT 'media';
ALTER TABLE public.stories ADD COLUMN IF NOT EXISTS media_bucket text NOT NULL DEFAULT 'media';
ALTER TABLE public.stories ALTER COLUMN media_url DROP NOT NULL;
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS media_path text;
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS media_bucket text NOT NULL DEFAULT 'media';

DO $$ BEGIN
  ALTER TABLE public.posts ADD CONSTRAINT posts_media_bucket_check CHECK (media_bucket IN ('media', 'private-media'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.stories ADD CONSTRAINT stories_media_bucket_check CHECK (media_bucket IN ('media', 'private-media'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.messages ADD CONSTRAINT messages_media_bucket_check CHECK (media_bucket IN ('media', 'private-media'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

GRANT INSERT (media_bucket) ON public.posts TO authenticated;
GRANT INSERT (media_bucket) ON public.stories TO authenticated;
GRANT INSERT (media_path, media_bucket) ON public.messages TO authenticated;

CREATE INDEX IF NOT EXISTS posts_media_path_idx ON public.posts (media_path) WHERE media_path IS NOT NULL;
CREATE INDEX IF NOT EXISTS stories_media_path_idx ON public.stories (media_path) WHERE media_path IS NOT NULL;

-- A row may only reference a file stored in its author's own folder.
DROP POLICY IF EXISTS "posts insert own" ON public.posts;
CREATE POLICY "posts insert own" ON public.posts FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND (media_path IS NULL OR split_part(media_path, '/', 1) = auth.uid()::text));
DROP POLICY IF EXISTS "stories insert own" ON public.stories;
CREATE POLICY "stories insert own" ON public.stories FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND (media_path IS NULL OR split_part(media_path, '/', 1) = auth.uid()::text));
DROP POLICY IF EXISTS "messages member insert" ON public.messages;
CREATE POLICY "messages member insert" ON public.messages FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = sender_id
    AND public.is_conversation_member(conversation_id)
    AND (media_path IS NULL OR split_part(media_path, '/', 1) = auth.uid()::text)
    AND NOT EXISTS (
      SELECT 1 FROM conversation_members m JOIN blocks b ON b.blocker_id = m.user_id AND b.blocked_id = auth.uid()
      WHERE m.conversation_id = messages.conversation_id)
  );

CREATE OR REPLACE FUNCTION public.try_uuid(t text)
RETURNS uuid LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
  RETURN t::uuid;
EXCEPTION WHEN others THEN
  RETURN NULL;
END;
$$;
GRANT EXECUTE ON FUNCTION public.try_uuid(text) TO authenticated, service_role;

DROP POLICY IF EXISTS "private media insert own" ON storage.objects;
CREATE POLICY "private media insert own" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'private-media'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND ((storage.foldername(name))[2] IS DISTINCT FROM 'dm'
         OR public.is_conversation_member(public.try_uuid((storage.foldername(name))[3])))
  );

DROP POLICY IF EXISTS "private media read authorized" ON storage.objects;
CREATE POLICY "private media read authorized" ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'private-media'
    AND (
      (storage.foldername(name))[1] = auth.uid()::text
      OR EXISTS (SELECT 1 FROM public.posts p WHERE p.media_bucket = 'private-media' AND p.media_path = objects.name)
      OR EXISTS (SELECT 1 FROM public.stories s WHERE s.media_bucket = 'private-media' AND s.media_path = objects.name)
      OR ((storage.foldername(name))[2] = 'dm'
          AND public.is_conversation_member(public.try_uuid((storage.foldername(name))[3])))
    )
  );

DROP POLICY IF EXISTS "private media delete own" ON storage.objects;
CREATE POLICY "private media delete own" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'private-media' AND (storage.foldername(name))[1] = auth.uid()::text);
