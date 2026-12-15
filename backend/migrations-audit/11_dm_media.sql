-- 2026-11-22: photos & videos in direct messages.
-- Additive only. A video message keeps its MP4 in media_path and a JPEG poster in media_thumb_path,
-- both in the sender's private folder <uid>/dm/<conversation>/ (readable by conversation members
-- through the existing "private media read authorized" storage policy).

ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS media_thumb_path text;
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS media_duration real;

DO $$ BEGIN
  ALTER TABLE public.messages ADD CONSTRAINT messages_media_thumb_owner_check
    CHECK (media_thumb_path IS NULL OR split_part(media_thumb_path, '/', 1) = sender_id::text);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  ALTER TABLE public.messages ADD CONSTRAINT messages_media_duration_check
    CHECK (media_duration IS NULL OR (media_duration >= 0 AND media_duration <= 600));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

GRANT INSERT (media_thumb_path, media_duration) ON public.messages TO authenticated;
