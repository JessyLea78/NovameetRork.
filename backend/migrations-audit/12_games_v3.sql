-- NovaGames v3: Hangman, Petit Bac, Dominoes in rooms + per-room settings + private per-player data.
-- Additive only.

ALTER TABLE public.game_rooms DROP CONSTRAINT IF EXISTS game_rooms_game_check;
ALTER TABLE public.game_rooms ADD CONSTRAINT game_rooms_game_check
  CHECK (game = ANY (ARRAY['ludo','snakes_ladders','checkers','memory','quiz','snake','2048','hangman','petitbac','dominoes']));

ALTER TABLE public.game_rooms ADD COLUMN IF NOT EXISTS settings jsonb NOT NULL DEFAULT '{}'::jsonb;

-- Private per-player data (hidden letters, Petit Bac answers, domino hands).
-- Written only by the games edge function (service role). Each player can read only their own row.
CREATE TABLE IF NOT EXISTS public.game_room_private (
  room_id uuid NOT NULL REFERENCES public.game_rooms(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  data jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (room_id, user_id)
);
ALTER TABLE public.game_room_private ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS game_room_private_own ON public.game_room_private;
CREATE POLICY game_room_private_own ON public.game_room_private
  FOR SELECT TO authenticated USING (user_id = auth.uid());
REVOKE ALL ON public.game_room_private FROM anon, authenticated;
GRANT SELECT ON public.game_room_private TO authenticated;
GRANT ALL ON public.game_room_private TO service_role;

-- Leaderboard for Hangman.
ALTER TABLE public.game_scores DROP CONSTRAINT IF EXISTS game_scores_game_check;
ALTER TABLE public.game_scores ADD CONSTRAINT game_scores_game_check
  CHECK (game = ANY (ARRAY['snake','2048','memory','quiz','hangman']));

CREATE OR REPLACE FUNCTION public.submit_game_score(game_kind text, score integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE me uuid := auth.uid(); cap int; result int;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  cap := CASE game_kind WHEN 'snake' THEN 2000 WHEN '2048' THEN 4000000
                        WHEN 'memory' THEN 5000 WHEN 'quiz' THEN 5000
                        WHEN 'hangman' THEN 2000 ELSE NULL END;
  IF cap IS NULL THEN RAISE EXCEPTION 'invalid game'; END IF;
  IF score IS NULL OR score < 0 OR score > cap THEN RAISE EXCEPTION 'invalid score'; END IF;
  INSERT INTO game_scores (user_id, game, best, updated_at) VALUES (me, game_kind, score, now())
  ON CONFLICT (user_id, game) DO UPDATE
    SET best = GREATEST(game_scores.best, excluded.best),
        updated_at = CASE WHEN excluded.best > game_scores.best THEN now() ELSE game_scores.updated_at END
  RETURNING best INTO result;
  RETURN result;
END;
$function$;
