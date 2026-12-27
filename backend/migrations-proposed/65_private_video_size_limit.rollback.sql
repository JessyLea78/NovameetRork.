-- Proposed config-only rollback. Does not modify or delete any stored object.
-- It only restores the previous ceiling for future uploads; already stored videos
-- remain untouched and readable under their existing access policies.
BEGIN;
DO $preflight$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM storage.buckets
     WHERE id = 'private-media' AND public = false
       AND file_size_limit = 262144000
       AND 'video/mp4' = ANY (allowed_mime_types)
       AND 'video/quicktime' = ANY (allowed_mime_types)
  ) THEN
    RAISE EXCEPTION 'private-media no longer matches the exact Build 53 250 MiB configuration; inspect before rollback';
  END IF;
END;
$preflight$;
UPDATE storage.buckets SET file_size_limit = 104857600 WHERE id = 'private-media';
COMMIT;
