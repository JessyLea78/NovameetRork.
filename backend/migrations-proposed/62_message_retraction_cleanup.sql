-- PROPOSED VERSIONED MIGRATION 62_message_retraction_cleanup: Build 52 compatibility/features.
-- Additive only; not yet applied to any Supabase project.
-- Target baseline is repository migrations through 55; verify against the exact
-- Primary project migration history and schema before any production application.
-- Local PostgreSQL 17 regression suite: ci/local-pg/test_build51_drafts.sh.
-- UNNUMBERED BUILD 51 DRAFT — secure global message retraction RPC.
-- Client flow: validate sender-owned private paths -> remove Storage objects -> call this RPC.
-- The RPC refuses to redact while any corresponding storage.objects row remains. A failed or
-- partial Storage removal therefore leaves the message and paths intact for a safe retry.
-- Storage deletion itself must use the Storage API; deleting storage.objects rows in SQL is unsafe.
BEGIN;
DO $preflight$
DECLARE missing_columns text[];
BEGIN
  IF to_regclass('public.messages') IS NULL OR to_regclass('public.conversations') IS NULL
     OR to_regclass('storage.objects') IS NULL THEN
    RAISE EXCEPTION 'retraction baseline tables are missing';
  END IF;
  IF to_regprocedure('public.retract_message(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'retract_message(uuid) already exists; inspect its owner, grants and definition before changing it';
  END IF;
  IF to_regprocedure('public.acting_uid()') IS NULL THEN
    RAISE EXCEPTION 'required acting identity helper is missing';
  END IF;
  SELECT array_agg(required.name ORDER BY required.name) INTO missing_columns
    FROM (VALUES
      ('public','messages','id'),('public','messages','conversation_id'),('public','messages','sender_id'),
      ('public','messages','body'),('public','messages','media_url'),('public','messages','media_path'),
      ('public','messages','media_bucket'),('public','messages','media_kind'),('public','messages','media_thumb_path'),
      ('public','messages','media_duration'),('public','messages','shared_post_id'),('public','messages','created_at'),
      ('public','messages','retracted_at'),('public','conversation_members','conversation_id'),('public','conversation_members','user_id'),
      ('public','conversations','id'),('public','conversations','last_message_at'),
      ('public','conversations','last_message_preview'),('storage','objects','bucket_id'),('storage','objects','name')
    ) AS required(schema_name,table_name,name)
   WHERE NOT EXISTS (
     SELECT 1 FROM information_schema.columns c
      WHERE c.table_schema=required.schema_name
        AND c.table_name=required.table_name
        AND c.column_name=required.name
   );
  IF cardinality(COALESCE(missing_columns, ARRAY[]::text[]))>0 THEN
    RAISE EXCEPTION 'retraction schema mismatch; missing required columns: %', missing_columns;
  END IF;
END;
$preflight$;

CREATE FUNCTION public.retract_message(p_message uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  me uuid := public.acting_uid();
  r public.messages%ROWTYPE;
  cleanup_path text;
  path_parts text[];
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'not_signed_in' USING ERRCODE='42501';
  END IF;
  SELECT m.* INTO r
    FROM public.messages m
   WHERE m.id=p_message
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'message_not_found' USING ERRCODE='42501';
  END IF;
  IF r.sender_id IS DISTINCT FROM me THEN
    RAISE EXCEPTION 'not_the_sender' USING ERRCODE='42501';
  END IF;
  -- A lost RPC response is safe to retry after the first transaction committed, even if
  -- conversation membership changed after the successful retraction.
  IF r.retracted_at IS NOT NULL THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.conversation_members cm
                  WHERE cm.conversation_id=r.conversation_id AND cm.user_id=me) THEN
    RAISE EXCEPTION 'not_a_member' USING ERRCODE='42501';
  END IF;

  IF r.media_path IS NOT NULL OR r.media_thumb_path IS NOT NULL THEN
    IF r.media_bucket IS DISTINCT FROM 'private-media' THEN
      RAISE EXCEPTION 'unsupported_media_bucket' USING ERRCODE='22023';
    END IF;
    FOREACH cleanup_path IN ARRAY ARRAY[r.media_path,r.media_thumb_path] LOOP
      IF cleanup_path IS NULL THEN CONTINUE; END IF;
      path_parts := pg_catalog.string_to_array(cleanup_path,'/');
      IF pg_catalog.cardinality(path_parts)<>4
         OR pg_catalog.lower(path_parts[1])<>me::text
         OR path_parts[2]<>'dm'
         OR pg_catalog.lower(path_parts[3])<>pg_catalog.lower(r.conversation_id::text)
         OR path_parts[4]=''
         OR pg_catalog.strpos(path_parts[4],'..')>0 THEN
        RAISE EXCEPTION 'invalid_private_dm_media_path' USING ERRCODE='42501';
      END IF;
      -- The Storage API must have removed the actual object and its metadata first. If it
      -- failed or only removed one of a video's two objects, keep every DB reference retryable.
      IF EXISTS (SELECT 1 FROM storage.objects o
                  WHERE o.bucket_id='private-media' AND o.name=cleanup_path) THEN
        RAISE EXCEPTION 'storage_cleanup_pending' USING ERRCODE='55000';
      END IF;
    END LOOP;
  END IF;

  UPDATE public.messages
     SET body='', media_url=NULL, media_path=NULL, media_bucket=NULL,
         media_kind=NULL, media_thumb_path=NULL, media_duration=NULL,
         shared_post_id=NULL, retracted_at=pg_catalog.now()
   WHERE id=p_message AND sender_id=me AND retracted_at IS NULL;
  UPDATE public.conversations
     SET last_message_preview='Message supprimé'
   WHERE id=r.conversation_id AND last_message_at=r.created_at;
END;
$$;
REVOKE ALL ON FUNCTION public.retract_message(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.retract_message(uuid) TO authenticated, service_role;
COMMIT;
