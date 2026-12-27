-- PROPOSED DATA-GUARDED ROLLBACK for 62_message_retraction_cleanup.
-- Never run against production without a separate reviewed recovery plan.
-- Does not remove messages or media; the official schema had no RPC before this draft.
BEGIN;
DO $preflight$
DECLARE definition text;
BEGIN
  IF to_regprocedure('public.retract_message(uuid)') IS NULL THEN
    RAISE EXCEPTION 'retract_message(uuid) is missing; refusing an unpaired rollback';
  END IF;
  definition := lower(pg_get_functiondef('public.retract_message(uuid)'::regprocedure));
  IF position('storage_cleanup_pending' IN definition)=0
     OR position('media_thumb_path' IN definition)=0
     OR position('not_the_sender' IN definition)=0
     OR position('search_path' IN definition)=0 THEN
    RAISE EXCEPTION 'installed retract_message(uuid) is not the guarded Build 51 definition; refusing to drop it';
  END IF;
END;
$preflight$;
DROP FUNCTION public.retract_message(uuid);
COMMIT;
