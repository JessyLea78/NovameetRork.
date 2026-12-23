-- Targeted regression test for migrations-drafts/build51_game_history.sql.
-- Run only in isolated local Supabase/Postgres after the normal schema migrations.
BEGIN;
CREATE TEMP TABLE build51_history_test_ids (outsider uuid) ON COMMIT DROP;
DO $fixtures$
DECLARE
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid();
  match_id uuid := gen_random_uuid();
  room_id uuid := gen_random_uuid();
  h public.game_history%ROWTYPE;
BEGIN
  INSERT INTO auth.users(id, aud, role, email, email_confirmed_at) VALUES
    (u1, 'authenticated', 'authenticated', u1 || '@build51-history.test', now()),
    (u2, 'authenticated', 'authenticated', u2 || '@build51-history.test', now()),
    (u3, 'authenticated', 'authenticated', u3 || '@build51-history.test', now());
  INSERT INTO pg_temp.build51_history_test_ids VALUES (u3);

  INSERT INTO public.game_matches(id, game, host_id, guest_id, status, state, turn_id, move_count, created_at, last_move_at)
  VALUES (match_id, 'tictactoe', u1, u2, 'active', '{"board":[0,0,0,0,0,0,0,0,0]}'::jsonb, u1, 0, now() - interval '3 minutes', now());
  UPDATE public.game_matches SET
    status='finished', winner_id=u1, end_reason='win', move_count=1, last_move_at=now(),
    state='{"board":[1,0,0,0,0,0,0,0,0],"last":0}'::jsonb
  WHERE id=match_id;
  SELECT * INTO h FROM public.game_history WHERE source_kind='match' AND source_id=match_id;
  IF h.id IS NULL OR cardinality(h.participants) <> 2 OR h.winner_id <> u1
     OR h.results->0->>'result' <> 'win' OR h.results->1->>'result' <> 'loss'
     OR jsonb_array_length(h.detail->'state'->'moves') <> 1 THEN
    RAISE EXCEPTION 'classic match result and move snapshot were not archived: %', row_to_json(h);
  END IF;

  INSERT INTO public.game_rooms(id, game, host_id, status, max_players, state, winner_id, end_reason, created_at, started_at, last_move_at, settings)
  VALUES (room_id, 'quiz', u1, 'active', 2,
    '{"phase":"reveal","index":0,"total":1,"scores":{"0":125,"1":0},"reveal":{"correct":"A","picks":{"0":"A","1":"B"},"gained":{"0":125,"1":0}}}'::jsonb,
    u1, 'win', now() - interval '5 minutes', now() - interval '4 minutes', now(), '{"category":"geo","difficulty":"hard"}'::jsonb);
  INSERT INTO public.game_room_players(room_id,user_id,seat,status,score,joined_at) VALUES
    (room_id,u1,0,'joined',125,now() - interval '4 minutes'),
    (room_id,u2,1,'joined',0,now() - interval '4 minutes');
  INSERT INTO public.game_room_secrets(room_id,data) VALUES (room_id,
    '{"questions":[{"q":"Capital of France?","a":["A","B"],"shuffled":["B","A"],"c":"geo","d":3}],"answers":{"0":{"0":{"choice":"A","remaining":8},"1":{"choice":"B","remaining":5}}}}'::jsonb);
  UPDATE public.game_rooms SET status='finished', version=version+1 WHERE id=room_id;
  SELECT * INTO h FROM public.game_history WHERE source_kind='room' AND source_id=room_id;
  IF h.id IS NULL OR h.game <> 'quiz' OR h.results->0->>'score' <> '125'
     OR h.detail->'quiz'->'questions'->0->>'q' <> 'Capital of France?'
     OR h.detail->'quiz'->'answers'->'0'->'1'->>'choice' <> 'B'
     OR h.detail->'settings'->>'difficulty' <> 'hard' THEN
    RAISE EXCEPTION 'Quiz question, answers, settings, or score were not preserved: %', row_to_json(h);
  END IF;
END;
$fixtures$;

-- RLS admits the two participants but not an unrelated account.
SELECT set_config('request.jwt.claims', json_build_object('sub', (SELECT participants[1] FROM public.game_history ORDER BY source_kind LIMIT 1), 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
SELECT public.record_solo_game_history(gen_random_uuid(), 'snake', 50, '{"source":"local"}'::jsonb);
DO $rls_participant$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM public.game_history;
  IF n < 3 THEN RAISE EXCEPTION 'participant cannot read online and solo history rows'; END IF;
  SELECT count(*) INTO n FROM public.game_history
   WHERE source_kind='solo' AND game='snake' AND results->0->>'score'='50';
  IF n <> 1 THEN RAISE EXCEPTION 'solo result was not persisted through the authenticated RPC'; END IF;
END;
$rls_participant$;
RESET ROLE;
SELECT set_config('request.jwt.claims', json_build_object('sub', (SELECT outsider FROM pg_temp.build51_history_test_ids), 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $rls_unrelated$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM public.game_history;
  IF n <> 0 THEN RAISE EXCEPTION 'unrelated player can read game history'; END IF;
END;
$rls_unrelated$;
RESET ROLE;
ROLLBACK;
