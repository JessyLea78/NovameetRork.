-- Proposed Build 53 Storage configuration change only; NOT applied.
-- Raises the private media bucket's upload ceiling from 100 MiB to 250 MiB.
-- Does not rewrite, move, delete, or re-encode any existing Storage object.
-- Before applying: verify project plan/global upload ceiling >= 250 MiB and confirm
-- the exact target project's migration ledger and bucket configuration.
BEGIN;

DO $preflight$
DECLARE
  current_limit bigint;
  bucket_public boolean;
  allowed_types text[];
BEGIN
  SELECT file_size_limit, public, allowed_mime_types
    INTO current_limit, bucket_public, allowed_types
    FROM storage.buckets
   WHERE id = 'private-media'
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'private-media bucket is missing; inspect the target project before changing it';
  END IF;
  IF bucket_public IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'private-media is unexpectedly public; refuse to alter its size limit';
  END IF;
  IF current_limit IS DISTINCT FROM 104857600 THEN
    RAISE EXCEPTION 'private-media size limit differs from the audited 100 MiB baseline; inspect before applying';
  END IF;
  IF allowed_types IS NULL
     OR NOT ('video/mp4' = ANY (allowed_types))
     OR NOT ('video/quicktime' = ANY (allowed_types)) THEN
    RAISE EXCEPTION 'private-media video MIME allowlist differs from the audited baseline';
  END IF;
END;
$preflight$;

UPDATE storage.buckets
   SET file_size_limit = 262144000
 WHERE id = 'private-media';

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM storage.buckets
     WHERE id = 'private-media' AND public = false
       AND file_size_limit = 262144000
       AND 'video/mp4' = ANY (allowed_mime_types)
       AND 'video/quicktime' = ANY (allowed_mime_types)
  ) THEN
    RAISE EXCEPTION 'private-media 250 MiB configuration verification failed';
  END IF;
END;
$verify$;

COMMIT;
