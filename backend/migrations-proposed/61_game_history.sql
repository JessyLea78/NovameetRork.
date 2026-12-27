-- PROPOSED VERSIONED MIGRATION 61_game_history: Build 52 compatibility/features.
-- Additive only; not yet applied to any Supabase project.
-- Target baseline is repository migrations through 55; verify against the exact
-- Primary project migration history and schema before any production application.
-- Local PostgreSQL 17 regression suite: ci/local-pg/test_build51_drafts.sh.
-- BUILD 51 DRAFT: durable per-player history for legacy game_matches and multiplayer game_rooms.
-- Apply only after review on an isolated local database. Never run against remote Supabase without authorization.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('public.game_history') IS NOT NULL THEN
    RAISE EXCEPTION 'build51 game history table already exists; audit before applying';
  END IF;
  IF to_regclass('public.game_matches') IS NULL
     OR to_regclass('public.game_rooms') IS NULL
     OR to_regclass('public.game_room_players') IS NULL
     OR to_regclass('public.game_room_secrets') IS NULL
     OR to_regclass('public.game_room_private') IS NULL
     OR to_regclass('public.profiles') IS NULL THEN
    RAISE EXCEPTION 'game history baseline tables are incomplete; audit before applying';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='public.game_room_secrets'::regclass AND relrowsecurity)
     OR EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='game_room_secrets')
     OR has_table_privilege('authenticated','public.game_room_secrets','SELECT') THEN
    RAISE EXCEPTION 'game_room_secrets is not the audited service-role-only private table';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='public.game_room_private'::regclass AND relrowsecurity)
     OR NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='game_room_private'
                    AND policyname='game_room_private_own' AND cmd='SELECT'
                    AND lower(coalesce(qual,'')) LIKE '%user_id%') THEN
    RAISE EXCEPTION 'game_room_private RLS differs from the audited per-player policy';
  END IF;
  IF to_regprocedure('public.record_solo_game_history(uuid,text,integer,jsonb)') IS NOT NULL
     OR to_regprocedure('public.capture_classic_game_move()') IS NOT NULL
     OR to_regprocedure('public.archive_game_match_history()') IS NOT NULL
     OR to_regprocedure('public.archive_game_room_history()') IS NOT NULL THEN
    RAISE EXCEPTION 'build51 game history function collision; audit before applying';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE NOT tgisinternal
       AND tgname IN ('game_matches_capture_history_move','game_matches_archive_history','game_rooms_archive_history')
  ) THEN
    RAISE EXCEPTION 'build51 game history trigger collision; audit before applying';
  END IF;
  IF to_regclass('public.game_history_participants_gin') IS NOT NULL
     OR to_regclass('public.game_history_player_date_idx') IS NOT NULL THEN
    RAISE EXCEPTION 'build51 game history index collision; audit before applying';
  END IF;
END;
$preflight$;

CREATE TABLE public.game_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_kind text NOT NULL CHECK (source_kind IN ('match', 'room', 'solo')),
  source_id uuid NOT NULL,
  sequence integer NOT NULL DEFAULT 1 CHECK (sequence > 0),
  game text NOT NULL,
  started_at timestamptz NOT NULL,
  finished_at timestamptz NOT NULL DEFAULT now(),
  winner_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  end_reason text,
  participants uuid[] NOT NULL CHECK (cardinality(participants) > 0),
  results jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(results) = 'array'),
  detail jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(detail) = 'object'),
  UNIQUE (source_kind, source_id, sequence)
);
CREATE INDEX game_history_participants_gin ON public.game_history USING gin (participants);
CREATE INDEX game_history_player_date_idx ON public.game_history (finished_at DESC, game);

ALTER TABLE public.game_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.game_history FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.game_history TO authenticated;
GRANT ALL ON public.game_history TO service_role;
CREATE POLICY game_history_select_participants ON public.game_history
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) = ANY(participants));

-- Solo games are recorded through an authenticated RPC; a client may only create a row for itself.
CREATE FUNCTION public.record_solo_game_history(p_source_id uuid, p_game text, p_score integer, p_detail jsonb DEFAULT '{}'::jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE me uuid := auth.uid(); cap integer;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF p_source_id IS NULL OR p_game NOT IN ('snake','2048','memory','quiz','hangman') THEN
    RAISE EXCEPTION 'invalid solo game';
  END IF;
  cap := CASE p_game WHEN 'snake' THEN 2000 WHEN '2048' THEN 4000000
                     WHEN 'memory' THEN 5000 WHEN 'quiz' THEN 5000 WHEN 'hangman' THEN 5000 END;
  IF p_score IS NULL OR p_score < 0 OR p_score > cap THEN RAISE EXCEPTION 'invalid score'; END IF;
  IF p_detail IS NULL OR jsonb_typeof(p_detail) <> 'object' OR octet_length(p_detail::text) > 40000 THEN
    RAISE EXCEPTION 'invalid game detail';
  END IF;
  INSERT INTO public.game_history(source_kind, source_id, sequence, game, started_at, finished_at,
                                  winner_id, end_reason, participants, results, detail)
  VALUES ('solo', p_source_id, 1, p_game, now(), now(), NULL, 'completed', ARRAY[me],
          jsonb_build_array(jsonb_build_object('user_id',me,'seat',0,'score',p_score,
            'points',p_score,'result','score')), p_detail)
  ON CONFLICT (source_kind, source_id, sequence) DO NOTHING;
  RETURN p_source_id;
END;
$$;
REVOKE ALL ON FUNCTION public.record_solo_game_history(uuid,text,integer,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_solo_game_history(uuid,text,integer,jsonb) TO authenticated;

-- Classic board-game moves are captured server-side without changing the existing RPC contract.
CREATE FUNCTION public.capture_classic_game_move()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE move_event jsonb;
BEGIN
  IF OLD.status = 'active' AND OLD.game IN ('tictactoe', 'connect4')
     AND NEW.move_count = OLD.move_count + 1 THEN
    move_event := jsonb_build_object(
      'number', NEW.move_count,
      'player_id', OLD.turn_id,
      'mark', CASE WHEN OLD.turn_id = OLD.host_id THEN 1 ELSE 2 END,
      'cell', NEW.state->'last',
      'board', NEW.state->'board'
    );
    NEW.state := jsonb_set(NEW.state, '{moves}',
      COALESCE(OLD.state->'moves', '[]'::jsonb) || jsonb_build_array(move_event), true);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.capture_classic_game_move() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER game_matches_capture_history_move
  BEFORE UPDATE OF state, move_count ON public.game_matches
  FOR EACH ROW EXECUTE FUNCTION public.capture_classic_game_move();

CREATE FUNCTION public.archive_game_match_history()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE participants uuid[]; results jsonb; points_host numeric; points_guest numeric;
BEGIN
  IF OLD.status <> 'active' OR NEW.status <> 'finished' THEN RETURN NEW; END IF;
  participants := ARRAY[NEW.host_id, NEW.guest_id];
  points_host := CASE WHEN NEW.winner_id IS NULL THEN 1 WHEN NEW.winner_id = NEW.host_id THEN 3 ELSE 0 END;
  points_guest := CASE WHEN NEW.winner_id IS NULL THEN 1 WHEN NEW.winner_id = NEW.guest_id THEN 3 ELSE 0 END;
  results := jsonb_build_array(
    jsonb_build_object('user_id', NEW.host_id, 'seat', 0,
      'score', CASE WHEN NEW.game = 'rps' THEN COALESCE((NEW.state->>'host_score')::numeric, 0)
                    ELSE CASE WHEN NEW.winner_id = NEW.host_id THEN 1 ELSE 0 END END,
      'points', points_host,
      'result', CASE WHEN NEW.winner_id IS NULL THEN 'draw' WHEN NEW.winner_id = NEW.host_id THEN 'win' ELSE 'loss' END),
    jsonb_build_object('user_id', NEW.guest_id, 'seat', 1,
      'score', CASE WHEN NEW.game = 'rps' THEN COALESCE((NEW.state->>'guest_score')::numeric, 0)
                    ELSE CASE WHEN NEW.winner_id = NEW.guest_id THEN 1 ELSE 0 END END,
      'points', points_guest,
      'result', CASE WHEN NEW.winner_id IS NULL THEN 'draw' WHEN NEW.winner_id = NEW.guest_id THEN 'win' ELSE 'loss' END)
  );
  INSERT INTO public.game_history(source_kind, source_id, sequence, game, started_at, finished_at,
                                  winner_id, end_reason, participants, results, detail)
  VALUES ('match', NEW.id, 1, NEW.game, NEW.created_at, NEW.last_move_at,
          NEW.winner_id, NEW.end_reason, participants, results,
          jsonb_build_object('state', NEW.state, 'move_count', NEW.move_count))
  ON CONFLICT (source_kind, source_id, sequence) DO NOTHING;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.archive_game_match_history() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER game_matches_archive_history
  AFTER UPDATE OF status ON public.game_matches
  FOR EACH ROW EXECUTE FUNCTION public.archive_game_match_history();

CREATE FUNCTION public.archive_game_room_history()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  next_sequence integer;
  member_ids uuid[];
  result_rows jsonb;
  detail_data jsonb;
BEGIN
  IF OLD.status <> 'active' OR NEW.status <> 'finished' THEN RETURN NEW; END IF;
  SELECT COALESCE(max(sequence), 0) + 1 INTO next_sequence
    FROM public.game_history WHERE source_kind = 'room' AND source_id = NEW.id;
  SELECT array_agg(p.user_id ORDER BY p.seat) INTO member_ids
    FROM public.game_room_players p
   WHERE p.room_id = NEW.id AND p.status IN ('joined', 'left');
  IF member_ids IS NULL OR cardinality(member_ids) = 0 THEN RETURN NEW; END IF;

  SELECT jsonb_agg(jsonb_build_object(
      'user_id', p.user_id,
      'seat', p.seat,
      'score', COALESCE((NEW.state->'scores'->>p.seat::text)::numeric, p.score::numeric, 0),
      'points', CASE WHEN NEW.winner_id IS NULL THEN 1 WHEN NEW.winner_id = p.user_id THEN 3 ELSE 0 END,
      'result', CASE WHEN NEW.winner_id IS NULL THEN 'draw' WHEN NEW.winner_id = p.user_id THEN 'win' ELSE 'loss' END
    ) ORDER BY p.seat)
    INTO result_rows
    FROM public.game_room_players p
   WHERE p.room_id = NEW.id AND p.status IN ('joined', 'left');

  -- Quiz state may contain revealed correct answers; game_room_secrets contains the
  -- question bank and per-player answer data. Persist neither in participant-visible history.
  -- Other games retain the legacy public state/settings snapshot.
  IF NEW.game = 'quiz' THEN
    detail_data := '{}'::jsonb;
  ELSE
    detail_data := jsonb_build_object('state', NEW.state, 'settings', NEW.settings);
  END IF;

  INSERT INTO public.game_history(source_kind, source_id, sequence, game, started_at, finished_at,
                                  winner_id, end_reason, participants, results, detail)
  VALUES ('room', NEW.id, next_sequence, NEW.game, COALESCE(NEW.started_at, NEW.created_at),
          NEW.last_move_at, NEW.winner_id, NEW.end_reason, member_ids,
          COALESCE(result_rows, '[]'::jsonb), detail_data)
  ON CONFLICT (source_kind, source_id, sequence) DO NOTHING;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.archive_game_room_history() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER game_rooms_archive_history
  AFTER UPDATE OF status ON public.game_rooms
  FOR EACH ROW EXECUTE FUNCTION public.archive_game_room_history();

-- Backfill already-finished legacy matches. Historical tic-tac-toe / Connect Four
-- move-by-move data did not exist before this migration; only the final board survives.
INSERT INTO public.game_history(source_kind, source_id, sequence, game, started_at, finished_at,
                                winner_id, end_reason, participants, results, detail)
SELECT 'match', m.id, 1, m.game, m.created_at, m.last_move_at, m.winner_id, m.end_reason,
       ARRAY[m.host_id, m.guest_id],
       jsonb_build_array(
         jsonb_build_object('user_id',m.host_id,'seat',0,
           'score',CASE WHEN m.game='rps' THEN COALESCE((m.state->>'host_score')::numeric,0) ELSE CASE WHEN m.winner_id=m.host_id THEN 1 ELSE 0 END END,
           'points',CASE WHEN m.winner_id IS NULL THEN 1 WHEN m.winner_id=m.host_id THEN 3 ELSE 0 END,
           'result',CASE WHEN m.winner_id IS NULL THEN 'draw' WHEN m.winner_id=m.host_id THEN 'win' ELSE 'loss' END),
         jsonb_build_object('user_id',m.guest_id,'seat',1,
           'score',CASE WHEN m.game='rps' THEN COALESCE((m.state->>'guest_score')::numeric,0) ELSE CASE WHEN m.winner_id=m.guest_id THEN 1 ELSE 0 END END,
           'points',CASE WHEN m.winner_id IS NULL THEN 1 WHEN m.winner_id=m.guest_id THEN 3 ELSE 0 END,
           'result',CASE WHEN m.winner_id IS NULL THEN 'draw' WHEN m.winner_id=m.guest_id THEN 'win' ELSE 'loss' END)),
       jsonb_build_object('state',m.state,'move_count',m.move_count)
  FROM public.game_matches m WHERE m.status='finished'
ON CONFLICT (source_kind, source_id, sequence) DO NOTHING;

-- Backfill the latest retained room state. A former rematch's overwritten state cannot be recovered.
INSERT INTO public.game_history(source_kind, source_id, sequence, game, started_at, finished_at,
                                winner_id, end_reason, participants, results, detail)
SELECT 'room', g.id, 1, g.game, COALESCE(g.started_at,g.created_at), g.last_move_at,
       g.winner_id, g.end_reason, p.member_ids, p.result_rows,
       CASE WHEN g.game='quiz' THEN '{}'::jsonb
            ELSE jsonb_build_object('state',g.state,'settings',g.settings) END
  FROM public.game_rooms g
  JOIN LATERAL (
    SELECT array_agg(r.user_id ORDER BY r.seat) AS member_ids,
           jsonb_agg(jsonb_build_object(
             'user_id',r.user_id,'seat',r.seat,
             'score',COALESCE((g.state->'scores'->>r.seat::text)::numeric,r.score::numeric,0),
             'points',CASE WHEN g.winner_id IS NULL THEN 1 WHEN g.winner_id=r.user_id THEN 3 ELSE 0 END,
             'result',CASE WHEN g.winner_id IS NULL THEN 'draw' WHEN g.winner_id=r.user_id THEN 'win' ELSE 'loss' END
           ) ORDER BY r.seat) AS result_rows
      FROM public.game_room_players r WHERE r.room_id=g.id AND r.status IN ('joined','left')
  ) p ON cardinality(p.member_ids)>0
 WHERE g.status='finished'
ON CONFLICT (source_kind, source_id, sequence) DO NOTHING;

COMMIT;
