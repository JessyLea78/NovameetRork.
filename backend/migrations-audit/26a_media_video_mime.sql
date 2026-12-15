-- 26a — Allow editorial videos (MP4) in the public media bucket (additive).
-- Previous value (05): image/jpeg, image/png, image/heic only.
-- Rollback (manual):
--   UPDATE storage.buckets SET allowed_mime_types = array['image/jpeg','image/png','image/heic'] WHERE id = 'media';
UPDATE storage.buckets
   SET allowed_mime_types = array_append(allowed_mime_types, 'video/mp4')
 WHERE id = 'media'
   AND NOT ('video/mp4' = ANY(allowed_mime_types));
SELECT id, public, file_size_limit, allowed_mime_types FROM storage.buckets WHERE id = 'media';
