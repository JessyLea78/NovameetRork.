-- Restores the retract_message implementation from backend/migrations-audit/43_message_deletions.sql.
BEGIN;
DO $preflight$
DECLARE definition text;
BEGIN
  IF to_regprocedure('public.retract_message(uuid)') IS NULL THEN
    RAISE EXCEPTION 'retract_message(uuid) is missing; refusing an unpaired rollback';
  END IF;
  definition := lower(pg_get_functiondef('public.retract_message(uuid)'::regprocedure));
  IF position('media_bucket = null' IN definition) = 0 THEN
    RAISE EXCEPTION 'Build 51 retraction cleanup is not installed; refusing to overwrite another function';
  END IF;
END;
$preflight$;
CREATE OR REPLACE FUNCTION public.retract_message(p_message uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := public.acting_uid(); r record;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not_signed_in' USING ERRCODE = '42501'; END IF;
  SELECT * INTO r FROM public.messages WHERE id = p_message;
  IF NOT FOUND THEN RAISE EXCEPTION 'message_not_found' USING ERRCODE = '42501'; END IF;
  IF r.sender_id <> me THEN RAISE EXCEPTION 'not_the_sender' USING ERRCODE = '42501'; END IF;
  IF r.retracted_at IS NOT NULL THEN RETURN; END IF;
  UPDATE public.messages SET body = '', media_url = NULL, media_path = NULL, media_kind = NULL,
    media_thumb_path = NULL, media_duration = NULL, shared_post_id = NULL, retracted_at = now()
   WHERE id = p_message;
  UPDATE public.conversations SET last_message_preview = 'Message supprimé'
   WHERE id = r.conversation_id AND last_message_at = r.created_at;
END $$;
REVOKE ALL ON FUNCTION public.retract_message(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retract_message(uuid) TO authenticated, service_role;
COMMIT;
