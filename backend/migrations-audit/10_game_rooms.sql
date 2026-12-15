-- 2026-11-22 (V2, update 3): NovaGames online rooms, 2 to 4 players.
-- Ludo, Snakes & Ladders, Checkers, Memory, Quiz battle, Snake arena and 2048 race.
-- Every write goes through the `games` edge function (service role), which validates turns and
-- rules; clients can only read the rooms they belong to. Hidden data (Memory deck, Quiz answers)
-- lives in game_room_secrets, which no client role can read.
-- Additive only: new tables, new helper function, extended block trigger.

-- ---------------------------------------------------------------- game_rooms
CREATE TABLE IF NOT EXISTS public.game_rooms (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  game         text NOT NULL CHECK (game IN ('ludo', 'snakes_ladders', 'checkers', 'memory', 'quiz', 'snake', '2048')),
  host_id      uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status       text NOT NULL DEFAULT 'lobby' CHECK (status IN ('lobby', 'active', 'finished', 'canceled')),
  max_players  int NOT NULL DEFAULT 4 CHECK (max_players BETWEEN 2 AND 4),
  state        jsonb NOT NULL DEFAULT '{}'::jsonb,
  turn_seat    int,
  version      int NOT NULL DEFAULT 0,
  winner_seat  int,
  winner_id    uuid,
  end_reason   text CHECK (end_reason IN ('win', 'draw', 'abandon', 'timeout', 'time_up')),
  created_at   timestamptz NOT NULL DEFAULT now(),
  started_at   timestamptz,
  last_move_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS game_rooms_host_idx ON public.game_rooms (host_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.game_room_players (
  room_id    uuid NOT NULL REFERENCES public.game_rooms(id) ON DELETE CASCADE,
  user_id    uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  seat       int NOT NULL CHECK (seat BETWEEN 0 AND 3),
  status     text NOT NULL DEFAULT 'invited' CHECK (status IN ('invited', 'joined', 'declined', 'left')),
  score      int NOT NULL DEFAULT 0,
  last_seen  timestamptz NOT NULL DEFAULT now(),
  joined_at  timestamptz,
  PRIMARY KEY (room_id, user_id),
  UNIQUE (room_id, seat)
);
CREATE INDEX IF NOT EXISTS game_room_players_user_idx ON public.game_room_players (user_id, status);

CREATE TABLE IF NOT EXISTS public.game_room_secrets (
  room_id uuid PRIMARY KEY REFERENCES public.game_rooms(id) ON DELETE CASCADE,
  data    jsonb NOT NULL DEFAULT '{}'::jsonb
);

-- Membership check without recursive RLS.
CREATE OR REPLACE FUNCTION public.is_room_member(room uuid, who uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM game_room_players WHERE room_id = room AND user_id = who);
$$;
REVOKE ALL ON FUNCTION public.is_room_member(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_room_member(uuid, uuid) TO authenticated, service_role;

ALTER TABLE public.game_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.game_room_players ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.game_room_secrets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.game_rooms, public.game_room_players, public.game_room_secrets FROM anon, authenticated;
GRANT SELECT ON public.game_rooms, public.game_room_players TO authenticated;

DROP POLICY IF EXISTS game_rooms_select_members ON public.game_rooms;
CREATE POLICY game_rooms_select_members ON public.game_rooms
  FOR SELECT TO authenticated USING (public.is_room_member(id, auth.uid()));
DROP POLICY IF EXISTS game_room_players_select_members ON public.game_room_players;
CREATE POLICY game_room_players_select_members ON public.game_room_players
  FOR SELECT TO authenticated USING (public.is_room_member(room_id, auth.uid()));
-- No write policy and no policy at all on secrets: only the service role writes / reads them.

-- ---------------------------------------------------------------- server role (games function)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.game_rooms, public.game_room_players, public.game_room_secrets TO service_role;
GRANT EXECUTE ON FUNCTION public.can_invite_to_game(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.is_blocked_between(uuid, uuid) TO service_role;

-- ---------------------------------------------------------------- blocking leaves rooms
-- A block makes the blocked member leave every open room the two share (the blocker stays);
-- a room left with fewer than 2 active members ends.
CREATE OR REPLACE FUNCTION public.on_block_leave_rooms()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE r record; active_count int;
BEGIN
  FOR r IN
    SELECT g.id, g.status FROM game_rooms g
    WHERE g.status IN ('lobby', 'active')
      AND EXISTS (SELECT 1 FROM game_room_players p WHERE p.room_id = g.id AND p.user_id = new.blocker_id AND p.status IN ('invited', 'joined'))
      AND EXISTS (SELECT 1 FROM game_room_players p WHERE p.room_id = g.id AND p.user_id = new.blocked_id AND p.status IN ('invited', 'joined'))
  LOOP
    UPDATE game_room_players SET status = 'left' WHERE room_id = r.id AND user_id = new.blocked_id;
    SELECT count(*) INTO active_count FROM game_room_players
      WHERE room_id = r.id AND status IN (CASE WHEN r.status = 'lobby' THEN 'invited' ELSE 'joined' END, 'joined');
    IF active_count < 2 THEN
      UPDATE game_rooms SET status = CASE WHEN status = 'lobby' THEN 'canceled' ELSE 'finished' END,
        end_reason = CASE WHEN status = 'active' THEN 'abandon' ELSE end_reason END,
        turn_seat = NULL, version = version + 1
      WHERE id = r.id;
    ELSE
      UPDATE game_rooms SET version = version + 1 WHERE id = r.id;
    END IF;
  END LOOP;
  RETURN new;
END;
$$;
DROP TRIGGER IF EXISTS blocks_leave_rooms_trg ON public.blocks;
CREATE TRIGGER blocks_leave_rooms_trg AFTER INSERT ON public.blocks
  FOR EACH ROW EXECUTE FUNCTION public.on_block_leave_rooms();

-- ---------------------------------------------------------------- realtime
-- Clients listen to game_rooms only (every write bumps `version`) and to their own
-- game_room_players rows for incoming invitations.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'game_rooms') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.game_rooms;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'game_room_players') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.game_room_players;
  END IF;
END;
$$;
