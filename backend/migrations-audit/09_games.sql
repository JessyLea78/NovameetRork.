-- 2026-11-22 (V2, update 2): NovaGames.
-- Online 1v1 matches (tic-tac-toe, connect four, rock-paper-scissors) with every move validated
-- by the server, hidden rock-paper-scissors picks, score leaderboards, score challenges between
-- friends, and the sound preferences used by push notifications.
-- Additive only: new tables, new functions, two new columns with defaults.

-- ---------------------------------------------------------------- sound preferences
ALTER TABLE public.private_profiles ADD COLUMN IF NOT EXISTS sound_messages boolean NOT NULL DEFAULT true;
ALTER TABLE public.private_profiles ADD COLUMN IF NOT EXISTS sound_invites boolean NOT NULL DEFAULT true;
GRANT UPDATE (sound_messages, sound_invites) ON public.private_profiles TO authenticated;

-- ---------------------------------------------------------------- game_matches
CREATE TABLE IF NOT EXISTS public.game_matches (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  game         text NOT NULL CHECK (game IN ('tictactoe', 'connect4', 'rps')),
  host_id      uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  guest_id     uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status       text NOT NULL DEFAULT 'invited'
               CHECK (status IN ('invited', 'active', 'finished', 'declined', 'canceled')),
  state        jsonb NOT NULL DEFAULT '{}'::jsonb,
  turn_id      uuid,
  winner_id    uuid,
  end_reason   text CHECK (end_reason IN ('win', 'draw', 'abandon', 'timeout')),
  move_count   int NOT NULL DEFAULT 0,
  created_at   timestamptz NOT NULL DEFAULT now(),
  last_move_at timestamptz NOT NULL DEFAULT now(),
  CHECK (host_id <> guest_id)
);
CREATE INDEX IF NOT EXISTS game_matches_host_idx ON public.game_matches (host_id, created_at DESC);
CREATE INDEX IF NOT EXISTS game_matches_guest_idx ON public.game_matches (guest_id, created_at DESC);

ALTER TABLE public.game_matches ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.game_matches FROM anon, authenticated;
GRANT SELECT ON public.game_matches TO authenticated;
DROP POLICY IF EXISTS game_matches_select_players ON public.game_matches;
CREATE POLICY game_matches_select_players ON public.game_matches
  FOR SELECT TO authenticated USING (auth.uid() = host_id OR auth.uid() = guest_id);
-- No write policy: every write goes through the functions below.

-- Hidden picks for rock-paper-scissors: nobody can read them, the server reveals a round
-- only when both players have played.
CREATE TABLE IF NOT EXISTS public.game_rps_picks (
  match_id uuid NOT NULL REFERENCES public.game_matches(id) ON DELETE CASCADE,
  round    int NOT NULL,
  user_id  uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  pick     text NOT NULL CHECK (pick IN ('rock', 'paper', 'scissors')),
  PRIMARY KEY (match_id, round, user_id)
);
ALTER TABLE public.game_rps_picks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.game_rps_picks FROM anon, authenticated;

-- ---------------------------------------------------------------- game_scores
CREATE TABLE IF NOT EXISTS public.game_scores (
  user_id    uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  game       text NOT NULL CHECK (game IN ('snake', '2048', 'memory', 'quiz')),
  best       int NOT NULL CHECK (best >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, game)
);
CREATE INDEX IF NOT EXISTS game_scores_board_idx ON public.game_scores (game, best DESC);
ALTER TABLE public.game_scores ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.game_scores FROM anon, authenticated;
GRANT SELECT ON public.game_scores TO authenticated;
DROP POLICY IF EXISTS game_scores_select_all ON public.game_scores;
CREATE POLICY game_scores_select_all ON public.game_scores
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR NOT is_blocked_between(auth.uid(), user_id));

-- ---------------------------------------------------------------- helpers
CREATE OR REPLACE FUNCTION public.game_label(g text)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE g WHEN 'tictactoe' THEN 'Morpion' WHEN 'connect4' THEN 'Puissance 4'
    WHEN 'rps' THEN 'Pierre-Feuille-Ciseaux' WHEN 'snake' THEN 'Snake' WHEN '2048' THEN '2048'
    WHEN 'memory' THEN 'Memory' WHEN 'quiz' THEN 'Quiz' ELSE g END;
$$;

-- Same anti-harassment rule as calls: the other person follows me or already wrote to me.
CREATE OR REPLACE FUNCTION public.can_invite_to_game(me uuid, other uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM profiles WHERE id = other)
    AND NOT is_blocked_between(me, other)
    AND (EXISTS (SELECT 1 FROM follows WHERE follower_id = other AND following_id = me)
      OR EXISTS (SELECT 1 FROM messages m
                 JOIN conversation_members a ON a.conversation_id = m.conversation_id AND a.user_id = me
                 WHERE m.sender_id = other));
$$;
REVOKE ALL ON FUNCTION public.can_invite_to_game(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.game_board(s jsonb)
RETURNS int[] LANGUAGE sql IMMUTABLE AS $$
  SELECT COALESCE(array_agg(v::int ORDER BY i), '{}')
  FROM jsonb_array_elements_text(s -> 'board') WITH ORDINALITY AS t(v, i);
$$;

CREATE OR REPLACE FUNCTION public.c4_run(b int[], r int, c int, dr int, dc int, mark int)
RETURNS int LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE n int := 0; rr int := r + dr; cc int := c + dc;
BEGIN
  WHILE rr BETWEEN 0 AND 5 AND cc BETWEEN 0 AND 6 AND b[rr * 7 + cc + 1] = mark LOOP
    n := n + 1; rr := rr + dr; cc := cc + dc;
  END LOOP;
  RETURN n;
END;
$$;

-- Invitations left unanswered for 10 minutes expire.
CREATE OR REPLACE FUNCTION public.expire_game_invites(who uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $$
  UPDATE game_matches SET status = 'canceled'
  WHERE status = 'invited' AND created_at < now() - interval '10 minutes'
    AND (host_id = who OR guest_id = who);
$$;
REVOKE ALL ON FUNCTION public.expire_game_invites(uuid) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------- create_game_invite
CREATE OR REPLACE FUNCTION public.create_game_invite(guest uuid, game_kind text)
RETURNS public.game_matches LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); r public.game_matches;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF guest IS NULL OR guest = me THEN RAISE EXCEPTION 'invalid player'; END IF;
  IF game_kind NOT IN ('tictactoe', 'connect4', 'rps') THEN RAISE EXCEPTION 'invalid game'; END IF;
  IF NOT can_invite_to_game(me, guest) THEN
    RAISE EXCEPTION 'invite not allowed: this person must follow you or have written to you first';
  END IF;
  PERFORM expire_game_invites(me);

  SELECT * INTO r FROM game_matches
  WHERE host_id = me AND guest_id = guest AND game = game_kind AND status = 'invited';
  IF r.id IS NOT NULL THEN RETURN r; END IF;

  IF (SELECT count(*) FROM game_matches WHERE host_id = me AND created_at > now() - interval '10 minutes') >= 10 THEN
    RAISE EXCEPTION 'too many invites, try again later';
  END IF;

  INSERT INTO game_matches (game, host_id, guest_id) VALUES (game_kind, me, guest) RETURNING * INTO r;
  INSERT INTO notifications (user_id, actor_id, kind, body)
  VALUES (guest, me, 'invite', 'vous invite à une partie de ' || game_label(game_kind));
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.create_game_invite(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_game_invite(uuid, text) TO authenticated;

-- ---------------------------------------------------------------- respond_game_invite
CREATE OR REPLACE FUNCTION public.respond_game_invite(target uuid, accept boolean)
RETURNS public.game_matches LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); c public.game_matches; r public.game_matches;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO c FROM game_matches WHERE id = target FOR UPDATE;
  IF c.id IS NULL OR (me <> c.host_id AND me <> c.guest_id) THEN RAISE EXCEPTION 'match not found'; END IF;
  IF me <> c.guest_id OR c.status <> 'invited' THEN RETURN c; END IF;
  IF c.created_at < now() - interval '10 minutes' THEN
    UPDATE game_matches SET status = 'canceled' WHERE id = c.id RETURNING * INTO r;
    RETURN r;
  END IF;
  IF NOT accept THEN
    UPDATE game_matches SET status = 'declined' WHERE id = c.id RETURNING * INTO r;
    RETURN r;
  END IF;
  IF is_blocked_between(c.host_id, c.guest_id) THEN RAISE EXCEPTION 'match unavailable'; END IF;

  UPDATE game_matches SET
    status = 'active',
    last_move_at = now(),
    turn_id = CASE WHEN c.game = 'rps' THEN NULL ELSE c.host_id END,
    state = CASE c.game
      WHEN 'tictactoe' THEN jsonb_build_object('board', to_jsonb(array_fill(0, ARRAY[9])))
      WHEN 'connect4'  THEN jsonb_build_object('board', to_jsonb(array_fill(0, ARRAY[42])), 'last', -1)
      ELSE jsonb_build_object('round', 1, 'host_score', 0, 'guest_score', 0,
                              'played', '[]'::jsonb, 'history', '[]'::jsonb)
    END
  WHERE id = c.id RETURNING * INTO r;
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.respond_game_invite(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.respond_game_invite(uuid, boolean) TO authenticated;

-- ---------------------------------------------------------------- play_game_move
CREATE OR REPLACE FUNCTION public.play_game_move(target uuid, move jsonb)
RETURNS public.game_matches LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  c public.game_matches; r public.game_matches;
  other uuid; mark int; b int[]; cell int; col int; drop_row int; won boolean := false; is_full boolean;
  lines int[] := ARRAY[[1,2,3],[4,5,6],[7,8,9],[1,4,7],[2,5,8],[3,6,9],[1,5,9],[3,5,7]];
  i int; rnd int; hp text; gp text; w text; hs int; gs int; s jsonb;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO c FROM game_matches WHERE id = target FOR UPDATE;
  IF c.id IS NULL OR (me <> c.host_id AND me <> c.guest_id) THEN RAISE EXCEPTION 'match not found'; END IF;
  IF c.status <> 'active' THEN RAISE EXCEPTION 'match is over'; END IF;
  other := CASE WHEN me = c.host_id THEN c.guest_id ELSE c.host_id END;
  mark := CASE WHEN me = c.host_id THEN 1 ELSE 2 END;

  IF c.game IN ('tictactoe', 'connect4') THEN
    IF c.turn_id <> me THEN RAISE EXCEPTION 'not your turn'; END IF;
    b := game_board(c.state);

    IF c.game = 'tictactoe' THEN
      cell := (move ->> 'cell')::int;
      IF cell IS NULL OR cell < 0 OR cell > 8 OR b[cell + 1] <> 0 THEN RAISE EXCEPTION 'invalid move'; END IF;
      b[cell + 1] := mark;
      FOR i IN 1..8 LOOP
        IF b[lines[i][1]] = mark AND b[lines[i][2]] = mark AND b[lines[i][3]] = mark THEN won := true; END IF;
      END LOOP;
      s := jsonb_build_object('board', to_jsonb(b), 'last', cell);
    ELSE
      col := (move ->> 'col')::int;
      IF col IS NULL OR col < 0 OR col > 6 THEN RAISE EXCEPTION 'invalid move'; END IF;
      drop_row := NULL;
      FOR i IN REVERSE 5..0 LOOP
        IF b[i * 7 + col + 1] = 0 THEN drop_row := i; EXIT; END IF;
      END LOOP;
      IF drop_row IS NULL THEN RAISE EXCEPTION 'column is is_full'; END IF;
      cell := drop_row * 7 + col;
      b[cell + 1] := mark;
      won := c4_run(b, drop_row, col, 0, 1, mark) + c4_run(b, drop_row, col, 0, -1, mark) >= 3
          OR c4_run(b, drop_row, col, 1, 0, mark) + c4_run(b, drop_row, col, -1, 0, mark) >= 3
          OR c4_run(b, drop_row, col, 1, 1, mark) + c4_run(b, drop_row, col, -1, -1, mark) >= 3
          OR c4_run(b, drop_row, col, 1, -1, mark) + c4_run(b, drop_row, col, -1, 1, mark) >= 3;
      s := jsonb_build_object('board', to_jsonb(b), 'last', cell);
    END IF;

    is_full := NOT (0 = ANY (b));
    UPDATE game_matches SET
      state = s,
      move_count = move_count + 1,
      last_move_at = now(),
      turn_id = CASE WHEN won OR is_full THEN NULL ELSE other END,
      status = CASE WHEN won OR is_full THEN 'finished' ELSE 'active' END,
      winner_id = CASE WHEN won THEN me ELSE NULL END,
      end_reason = CASE WHEN won THEN 'win' WHEN is_full THEN 'draw' ELSE NULL END
    WHERE id = c.id RETURNING * INTO r;
    RETURN r;
  END IF;

  -- Rock-paper-scissors, first to 3 points (max 15 rounds).
  rnd := (c.state ->> 'round')::int;
  IF (move ->> 'pick') NOT IN ('rock', 'paper', 'scissors') THEN RAISE EXCEPTION 'invalid move'; END IF;
  INSERT INTO game_rps_picks (match_id, round, user_id, pick)
  VALUES (c.id, rnd, me, move ->> 'pick') ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RAISE EXCEPTION 'already played this round'; END IF;

  SELECT pick INTO hp FROM game_rps_picks WHERE match_id = c.id AND round = rnd AND user_id = c.host_id;
  SELECT pick INTO gp FROM game_rps_picks WHERE match_id = c.id AND round = rnd AND user_id = c.guest_id;

  IF hp IS NULL OR gp IS NULL THEN
    UPDATE game_matches SET
      state = jsonb_set(state, '{played}', COALESCE(state -> 'played', '[]'::jsonb) || to_jsonb(me::text)),
      move_count = move_count + 1, last_move_at = now()
    WHERE id = c.id RETURNING * INTO r;
    RETURN r;
  END IF;

  w := CASE WHEN hp = gp THEN 'draw'
            WHEN (hp = 'rock' AND gp = 'scissors') OR (hp = 'paper' AND gp = 'rock')
              OR (hp = 'scissors' AND gp = 'paper') THEN 'host'
            ELSE 'guest' END;
  hs := (c.state ->> 'host_score')::int + CASE WHEN w = 'host' THEN 1 ELSE 0 END;
  gs := (c.state ->> 'guest_score')::int + CASE WHEN w = 'guest' THEN 1 ELSE 0 END;
  s := jsonb_build_object(
    'round', rnd + 1, 'host_score', hs, 'guest_score', gs, 'played', '[]'::jsonb,
    'history', COALESCE(c.state -> 'history', '[]'::jsonb)
               || jsonb_build_array(jsonb_build_object('r', rnd, 'h', hp, 'g', gp, 'w', w)));

  UPDATE game_matches SET
    state = s, move_count = move_count + 1, last_move_at = now(),
    status = CASE WHEN hs >= 3 OR gs >= 3 OR rnd >= 15 THEN 'finished' ELSE 'active' END,
    winner_id = CASE WHEN hs >= 3 OR (rnd >= 15 AND hs > gs) THEN c.host_id
                     WHEN gs >= 3 OR (rnd >= 15 AND gs > hs) THEN c.guest_id ELSE NULL END,
    end_reason = CASE WHEN hs >= 3 OR gs >= 3 OR (rnd >= 15 AND hs <> gs) THEN 'win'
                      WHEN rnd >= 15 THEN 'draw' ELSE NULL END
  WHERE id = c.id RETURNING * INTO r;
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.play_game_move(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.play_game_move(uuid, jsonb) TO authenticated;

-- ---------------------------------------------------------------- leave_game
-- Host cancels a pending invite; guest declines it; leaving a running match gives the win
-- to the other player.
CREATE OR REPLACE FUNCTION public.leave_game(target uuid)
RETURNS public.game_matches LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); c public.game_matches; r public.game_matches;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO c FROM game_matches WHERE id = target FOR UPDATE;
  IF c.id IS NULL OR (me <> c.host_id AND me <> c.guest_id) THEN RAISE EXCEPTION 'match not found'; END IF;
  IF c.status = 'invited' THEN
    UPDATE game_matches SET status = CASE WHEN me = c.host_id THEN 'canceled' ELSE 'declined' END
    WHERE id = c.id RETURNING * INTO r;
    RETURN r;
  END IF;
  IF c.status <> 'active' THEN RETURN c; END IF;
  UPDATE game_matches SET status = 'finished', turn_id = NULL, end_reason = 'abandon',
    winner_id = CASE WHEN me = c.host_id THEN c.guest_id ELSE c.host_id END
  WHERE id = c.id RETURNING * INTO r;
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.leave_game(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.leave_game(uuid) TO authenticated;

-- ---------------------------------------------------------------- claim_game_timeout
-- If the opponent has not played for 90 seconds while it is their move, the waiting player wins.
CREATE OR REPLACE FUNCTION public.claim_game_timeout(target uuid)
RETURNS public.game_matches LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); c public.game_matches; r public.game_matches; other uuid; waiting boolean;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO c FROM game_matches WHERE id = target FOR UPDATE;
  IF c.id IS NULL OR (me <> c.host_id AND me <> c.guest_id) THEN RAISE EXCEPTION 'match not found'; END IF;
  IF c.status <> 'active' OR c.last_move_at > now() - interval '90 seconds' THEN RETURN c; END IF;
  other := CASE WHEN me = c.host_id THEN c.guest_id ELSE c.host_id END;
  IF c.game = 'rps' THEN
    waiting := (c.state -> 'played') ? me::text AND NOT ((c.state -> 'played') ? other::text);
  ELSE
    waiting := c.turn_id = other;
  END IF;
  IF NOT waiting THEN RETURN c; END IF;
  UPDATE game_matches SET status = 'finished', turn_id = NULL, end_reason = 'timeout', winner_id = me
  WHERE id = c.id RETURNING * INTO r;
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.claim_game_timeout(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_game_timeout(uuid) TO authenticated;

-- ---------------------------------------------------------------- scores
CREATE OR REPLACE FUNCTION public.submit_game_score(game_kind text, score int)
RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); cap int; result int;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  cap := CASE game_kind WHEN 'snake' THEN 2000 WHEN '2048' THEN 4000000
                        WHEN 'memory' THEN 5000 WHEN 'quiz' THEN 5000 ELSE NULL END;
  IF cap IS NULL THEN RAISE EXCEPTION 'invalid game'; END IF;
  IF score IS NULL OR score < 0 OR score > cap THEN RAISE EXCEPTION 'invalid score'; END IF;
  INSERT INTO game_scores (user_id, game, best, updated_at) VALUES (me, game_kind, score, now())
  ON CONFLICT (user_id, game) DO UPDATE
    SET best = GREATEST(game_scores.best, excluded.best),
        updated_at = CASE WHEN excluded.best > game_scores.best THEN now() ELSE game_scores.updated_at END
  RETURNING best INTO result;
  RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_game_score(text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_game_score(text, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_score_challenge(friend uuid, game_kind text, score int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF friend IS NULL OR friend = me THEN RAISE EXCEPTION 'invalid player'; END IF;
  IF game_kind NOT IN ('snake', '2048', 'memory', 'quiz') THEN RAISE EXCEPTION 'invalid game'; END IF;
  IF score IS NULL OR score < 0 OR score > 4000000 THEN RAISE EXCEPTION 'invalid score'; END IF;
  IF NOT can_invite_to_game(me, friend) THEN
    RAISE EXCEPTION 'invite not allowed: this person must follow you or have written to you first';
  END IF;
  IF (SELECT count(*) FROM notifications WHERE actor_id = me AND kind = 'invite'
        AND created_at > now() - interval '10 minutes') >= 10 THEN
    RAISE EXCEPTION 'too many invites, try again later';
  END IF;
  INSERT INTO notifications (user_id, actor_id, kind, body)
  VALUES (friend, me, 'invite', 'vous défie de battre son score de ' || score || ' à ' || game_label(game_kind));
END;
$$;
REVOKE ALL ON FUNCTION public.send_score_challenge(uuid, text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_score_challenge(uuid, text, int) TO authenticated;

-- ---------------------------------------------------------------- blocking ends matches
CREATE OR REPLACE FUNCTION public.on_block_end_games()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  UPDATE game_matches SET status = CASE WHEN status = 'invited' THEN 'canceled' ELSE 'finished' END,
    turn_id = NULL, end_reason = CASE WHEN status = 'active' THEN 'abandon' ELSE end_reason END
  WHERE status IN ('invited', 'active')
    AND ((host_id = new.blocker_id AND guest_id = new.blocked_id)
      OR (host_id = new.blocked_id AND guest_id = new.blocker_id));
  RETURN new;
END;
$$;
DROP TRIGGER IF EXISTS blocks_end_games_trg ON public.blocks;
CREATE TRIGGER blocks_end_games_trg AFTER INSERT ON public.blocks
  FOR EACH ROW EXECUTE FUNCTION public.on_block_end_games();

-- ---------------------------------------------------------------- realtime
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'game_matches') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.game_matches;
  END IF;
END;
$$;

-- ---------------------------------------------------------------- server role (push function)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.game_matches, public.game_rps_picks, public.game_scores TO service_role;
