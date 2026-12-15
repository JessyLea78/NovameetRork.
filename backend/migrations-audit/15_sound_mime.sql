-- 2026-11-23: personal story sounds (voice recordings / imported audio) live in
-- private-media/<uid>/sounds/<uuid>.m4a. The bucket only accepted images and videos,
-- so add the AAC/M4A audio types. Additive; bucket stays private, size limit unchanged.
UPDATE storage.buckets
   SET allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/heic', 'video/quicktime', 'video/mp4',
                                  'audio/mp4', 'audio/x-m4a', 'audio/aac']
 WHERE id = 'private-media';

-- Rollback:
-- UPDATE storage.buckets SET allowed_mime_types = ARRAY['image/jpeg','image/png','image/heic','video/quicktime','video/mp4']
--  WHERE id = 'private-media';
