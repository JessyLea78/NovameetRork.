-- READ-ONLY inventory for a DBA/owner-authorized SQL editor on the PRIMARY NovaMeet project.
-- Does not change rows, schema, Storage objects, policies, or permissions; never downloads media bytes.
-- Run against konpsvqdyqrbmcfefabu only. No service-role key belongs in source control.
BEGIN TRANSACTION READ ONLY;

-- A. Current row/reference counts (compare with the owner's independently observed counts).
SELECT
  count(*) AS posts_total,
  count(*) FILTER (WHERE media_url IS NOT NULL AND btrim(media_url) <> '') AS posts_with_media_url,
  count(*) FILTER (WHERE media_path IS NOT NULL AND btrim(media_path) <> '') AS posts_with_media_path,
  count(*) FILTER (WHERE media_url IS NOT NULL AND btrim(media_url) <> ''
                    OR media_path IS NOT NULL AND btrim(media_path) <> '') AS posts_with_any_primary_media,
  count(*) FILTER (WHERE kind = 'photo') AS photo_posts,
  count(*) FILTER (WHERE kind = 'photo' AND (media_url IS NOT NULL OR media_path IS NOT NULL)) AS photo_posts_with_media_ref
FROM public.posts;

SELECT count(*) AS post_media_rows FROM public.post_media;

-- B. Storage inventory metadata only; excludes file bytes and unrelated buckets.
SELECT bucket_id, count(*) AS objects, sum(coalesce((metadata->>'size')::bigint, 0)) AS bytes
FROM storage.objects
WHERE bucket_id IN ('media', 'private-media')
GROUP BY bucket_id
ORDER BY bucket_id;

-- C. Resolve each existing primary post/post_media reference against exact bucket + object name.
-- A public/signed/authenticated Supabase Storage URL is parsed into bucket/path; external URLs
-- are left explicitly marked external. If bucket is absent, both existing media buckets are
-- checked and ambiguous matches are flagged, never chosen automatically.
WITH refs AS (
  SELECT 'posts'::text AS source_table, p.id AS post_id, p.user_id, p.kind,
         p.media_bucket AS bucket_hint, p.media_path AS path_hint, p.media_url AS url_hint
  FROM public.posts p
  WHERE nullif(btrim(p.media_url), '') IS NOT NULL OR nullif(btrim(p.media_path), '') IS NOT NULL
  UNION ALL
  SELECT 'post_media'::text, p.id, p.user_id, pm.kind,
         pm.media_bucket, pm.media_path, pm.media_url
  FROM public.post_media pm
  JOIN public.posts p ON p.id = pm.post_id
  WHERE nullif(btrim(pm.media_url), '') IS NOT NULL OR nullif(btrim(pm.media_path), '') IS NOT NULL
), parsed AS (
  SELECT r.*,
         regexp_match(r.url_hint,
           '/storage/v1/object/(?:public|sign|authenticated)/([^/]+)/([^?]+)') AS storage_url_parts
  FROM refs r
), normalized AS (
  SELECT source_table, post_id, user_id, kind, url_hint,
         coalesce(storage_url_parts[1], nullif(bucket_hint, '')) AS resolved_bucket,
         coalesce(nullif(path_hint, ''), storage_url_parts[2]) AS object_name,
         CASE WHEN storage_url_parts IS NOT NULL THEN 'supabase_storage_url'
              WHEN nullif(path_hint, '') IS NOT NULL THEN 'stored_path'
              WHEN nullif(url_hint, '') IS NOT NULL THEN 'external_or_unparsed_url'
              ELSE 'no_reference' END AS reference_source
  FROM parsed
), matches AS (
  SELECT n.*,
         count(o.name) AS matching_object_count,
         string_agg(DISTINCT o.bucket_id || '/' || o.name, ' | ' ORDER BY o.bucket_id || '/' || o.name) AS matched_storage_object
  FROM normalized n
  LEFT JOIN storage.objects o
    ON o.name = n.object_name
   AND o.bucket_id IN ('media', 'private-media')
   AND (n.resolved_bucket IS NULL OR o.bucket_id = n.resolved_bucket)
  GROUP BY n.source_table, n.post_id, n.user_id, n.kind, n.url_hint,
           n.resolved_bucket, n.object_name, n.reference_source
)
SELECT source_table, post_id, user_id, kind, reference_source,
       resolved_bucket, object_name, matching_object_count,
       CASE WHEN matching_object_count = 0 AND reference_source = 'external_or_unparsed_url' THEN 'external_or_unparsed'
            WHEN matching_object_count = 0 THEN 'missing_object_or_path_mismatch'
            WHEN matching_object_count > 1 THEN 'ambiguous_multiple_matches'
            ELSE 'matched' END AS resolution,
       matched_storage_object
FROM matches
ORDER BY source_table, post_id;

-- D. Candidate Storage objects not referenced by either posts or post_media.
-- This is an inventory only: do not call these "orphans"; stories, messages, avatars and other
-- features can legitimately use the same buckets. No object is selected for deletion.
WITH refs AS (
  SELECT p.media_bucket AS bucket_hint, p.media_path AS path_hint, p.media_url AS url_hint
  FROM public.posts p
  UNION ALL
  SELECT pm.media_bucket, pm.media_path, pm.media_url
  FROM public.post_media pm
), parsed AS (
  SELECT r.*, regexp_match(r.url_hint,
    '/storage/v1/object/(?:public|sign|authenticated)/([^/]+)/([^?]+)') AS parts
  FROM refs r
), names AS (
  SELECT coalesce(nullif(bucket_hint, ''), parts[1]) AS bucket_id,
         coalesce(nullif(path_hint, ''), parts[2]) AS object_name
  FROM parsed
)
SELECT o.bucket_id, count(*) AS unreferenced_by_posts_or_post_media
FROM storage.objects o
WHERE o.bucket_id IN ('media', 'private-media')
  AND NOT EXISTS (SELECT 1 FROM names n WHERE n.bucket_id = o.bucket_id AND n.object_name = o.name)
GROUP BY o.bucket_id
ORDER BY o.bucket_id;

COMMIT;
