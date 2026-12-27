-- PROPOSED DATA-GUARDED ROLLBACK for 61_game_history.
-- Never run against production without a separate reviewed recovery plan.
-- Does not touch legacy game tables. The optional state.moves JSON snapshots already
-- captured in game_matches are intentionally retained as harmless game state data.
BEGIN;
DO $safe_rollback$
BEGIN
  IF to_regclass('public.game_history') IS NULL THEN
    RAISE EXCEPTION 'game_history is not installed; refusing an unpaired rollback';
  END IF;
  IF EXISTS (SELECT 1 FROM public.game_history) THEN
    RAISE EXCEPTION 'game_history contains archived rows; export/retain them and use a reviewed data-preserving rollback';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='public.game_history'::regclass AND relrowsecurity)
     OR NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='game_history'
                    AND policyname='game_history_select_participants' AND cmd='SELECT')
     OR to_regprocedure('public.record_solo_game_history(uuid,text,integer,jsonb)') IS NULL
     OR to_regprocedure('public.archive_game_room_history()') IS NULL
     OR to_regprocedure('public.archive_game_match_history()') IS NULL
     OR to_regprocedure('public.capture_classic_game_move()') IS NULL THEN
    RAISE EXCEPTION 'game_history Build 51 object set differs from the paired migration; refusing rollback';
  END IF;
END;
$safe_rollback$;
DROP TRIGGER IF EXISTS game_rooms_archive_history ON public.game_rooms;
DROP TRIGGER IF EXISTS game_matches_archive_history ON public.game_matches;
DROP TRIGGER IF EXISTS game_matches_capture_history_move ON public.game_matches;
DROP FUNCTION IF EXISTS public.archive_game_room_history();
DROP FUNCTION IF EXISTS public.archive_game_match_history();
DROP FUNCTION IF EXISTS public.capture_classic_game_move();
DROP FUNCTION IF EXISTS public.record_solo_game_history(uuid,text,integer,jsonb);
DROP TABLE public.game_history;
COMMIT;
