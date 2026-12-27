-- Transactional regression for migrations-drafts/build51_game_history.sql.
-- Uses real audited schemas from migrations 09, 10 and 12. Focus: archive integrity, player-only
-- history RLS, per-player private-room isolation, and no quiz prompt/answer disclosure.
BEGIN;
CREATE TEMP TABLE build51_history_ids (
  u1 uuid, u2 uuid, u3 uuid, match_id uuid, room_id uuid, secret_marker text
) ON COMMIT DROP;
GRANT SELECT ON pg_temp.build51_history_ids TO authenticated;
DO $fixtures$
DECLARE
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid();
  match_id uuid := gen_random_uuid();
  v_room_id uuid := gen_random_uuid();
  solo_id uuid := gen_random_uuid();
  secret_marker text := 'B51_QUIZ_SECRET_DO_NOT_EXPOSE';
  h public.game_history%ROWTYPE;
BEGIN
  INSERT INTO pg_temp.build51_history_ids VALUES(u1,u2,u3,match_id,v_room_id,secret_marker);
  INSERT INTO auth.users(id, aud, role, email, email_confirmed_at) VALUES
    (u1, 'authenticated', 'authenticated', u1 || '@build51-history.test', now()),
    (u2, 'authenticated', 'authenticated', u2 || '@build51-history.test', now()),
    (u3, 'authenticated', 'authenticated', u3 || '@build51-history.test', now());

  -- Legacy match archive and move capture.
  INSERT INTO public.game_matches(id, game, host_id, guest_id, status, state, turn_id, move_count, created_at, last_move_at)
  VALUES (match_id, 'tictactoe', u1, u2, 'active', '{"board":[0,0,0,0,0,0,0,0,0]}'::jsonb, u1, 0, now() - interval '3 minutes', now());
  UPDATE public.game_matches SET
    state='{"board":[1,0,0,0,0,0,0,0,0],"last":0}'::jsonb,
    move_count=1, last_move_at=now() - interval '1 minute'
  WHERE id=match_id;
  UPDATE public.game_matches SET status='finished', winner_id=u1, end_reason='win', last_move_at=now()
   WHERE id=match_id;
  SELECT * INTO h FROM public.game_history WHERE source_kind='match' AND source_id=match_id;
  IF h.id IS NULL OR cardinality(h.participants) <> 2 OR h.winner_id <> u1
     OR h.results->0->>'result' <> 'win' OR h.results->1->>'result' <> 'loss'
     OR jsonb_array_length(h.detail->'state'->'moves') <> 1 THEN
    RAISE EXCEPTION 'classic match result/move archive incorrect: %', row_to_json(h);
  END IF;

  -- Quiz secrets exist in both transient state and service-only table.
  INSERT INTO public.game_rooms(id, game, host_id, status, max_players, state, winner_id, end_reason, created_at, started_at, last_move_at, settings)
  VALUES (v_room_id, 'quiz', u1, 'active', 2,
    jsonb_build_object('phase','reveal','correct',secret_marker,'scores',jsonb_build_object('0',125,'1',0)),
    u1, NULL, now() - interval '5 minutes', now() - interval '4 minutes', now(),
    '{"category":"geo","difficulty":"hard"}'::jsonb);
  INSERT INTO public.game_room_players(room_id,user_id,seat,status,score,joined_at) VALUES
    (v_room_id,u1,0,'joined',125,now() - interval '4 minutes'),
    (v_room_id,u2,1,'joined',0,now() - interval '4 minutes');
  INSERT INTO public.game_room_secrets(room_id,data) VALUES (v_room_id,
    jsonb_build_object('question',secret_marker,'correct_answer',secret_marker,'answers',jsonb_build_object('u2',secret_marker)));
  INSERT INTO public.game_room_private(room_id,user_id,data) VALUES
    (v_room_id,u1,jsonb_build_object('private_answer',secret_marker));
  UPDATE public.game_rooms SET status='finished', end_reason='win', version=version+1, last_move_at=now()
   WHERE id=v_room_id;
  SELECT * INTO h FROM public.game_history WHERE source_kind='room' AND source_id=v_room_id;
  IF h.id IS NULL OR h.game<>'quiz' OR h.results->0->>'score'<>'125'
     OR h.detail<>'{}'::jsonb OR h.detail::text LIKE '%'||secret_marker||'%' THEN
    RAISE EXCEPTION 'Quiz private answer/state leaked into archived history: %', row_to_json(h);
  END IF;

  PERFORM set_config('request.jwt.claims',json_build_object('sub',u1,'role','authenticated')::text,true);
  PERFORM public.record_solo_game_history(solo_id, 'snake', 50, '{"source":"local"}'::jsonb);
  IF NOT EXISTS (
    SELECT 1 FROM public.game_history
     WHERE source_kind='solo' AND source_id=solo_id AND participants=ARRAY[u1]
       AND results->0->>'score'='50' AND results->0->>'result'='score'
  ) THEN
    RAISE EXCEPTION 'solo result was not persisted';
  END IF;
END;
$fixtures$;

-- A second participant can read the aggregate record, but not another player's room-private row.
SELECT set_config('request.jwt.claims', json_build_object('sub',(SELECT u2 FROM pg_temp.build51_history_ids),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $participant$
DECLARE n integer; v_room_id uuid := (SELECT room_id FROM pg_temp.build51_history_ids);
BEGIN
  SELECT count(*) INTO n FROM public.game_history WHERE source_kind='room' AND source_id=v_room_id;
  IF n<>1 THEN RAISE EXCEPTION 'Quiz participant cannot read aggregate history'; END IF;
  SELECT count(*) INTO n FROM public.game_room_private WHERE room_id=v_room_id;
  IF n<>0 THEN RAISE EXCEPTION 'player 2 can read player 1 private game data'; END IF;
  BEGIN
    PERFORM data FROM public.game_room_secrets WHERE room_id=v_room_id;
    RAISE EXCEPTION 'authenticated participant can read service-only Quiz secrets';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$participant$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub',(SELECT u1 FROM pg_temp.build51_history_ids),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $owner$
DECLARE n integer; v_room_id uuid := (SELECT room_id FROM pg_temp.build51_history_ids);
BEGIN
  SELECT count(*) INTO n FROM public.game_room_private WHERE room_id=v_room_id;
  IF n<>1 THEN RAISE EXCEPTION 'private game data owner cannot read their own row'; END IF;
END;
$owner$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub',(SELECT u3 FROM pg_temp.build51_history_ids),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $outsider$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM public.game_history;
  IF n<>0 THEN RAISE EXCEPTION 'unrelated account can read game history'; END IF;
END;
$outsider$;
RESET ROLE;
ROLLBACK;
