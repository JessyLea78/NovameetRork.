-- 2026-11-22 (V2, update 1): real 1:1 voice and video calls (WebRTC peer-to-peer + CallKit)
-- and push token storage. Additive only: new tables, new functions, one new trigger on blocks.
-- No existing row is modified.
--
-- Media never touches the server: audio/video flow peer-to-peer (or through the TURN relay,
-- encrypted with DTLS-SRTP). The database only stores call metadata (who, when, status) and
-- short-lived signaling rows (SDP / ICE candidates) that are deleted when the call ends.

-- ---------------------------------------------------------------- calls
CREATE TABLE IF NOT EXISTS public.calls (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  caller_id       uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  callee_id       uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind            text NOT NULL CHECK (kind IN ('audio', 'video')),
  status          text NOT NULL DEFAULT 'ringing'
                  CHECK (status IN ('ringing', 'accepted', 'declined', 'missed', 'canceled', 'ended', 'failed', 'busy')),
  created_at      timestamptz NOT NULL DEFAULT now(),
  answered_at     timestamptz,
  ended_at        timestamptz,
  heartbeat_at    timestamptz NOT NULL DEFAULT now(),
  CHECK (caller_id <> callee_id)
);

CREATE INDEX IF NOT EXISTS calls_callee_idx ON public.calls (callee_id, created_at DESC);
CREATE INDEX IF NOT EXISTS calls_caller_idx ON public.calls (caller_id, created_at DESC);
CREATE INDEX IF NOT EXISTS calls_conversation_idx ON public.calls (conversation_id, created_at DESC);
CREATE INDEX IF NOT EXISTS calls_active_idx ON public.calls (status) WHERE status IN ('ringing', 'accepted');

ALTER TABLE public.calls ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.calls FROM anon, authenticated;
GRANT SELECT ON public.calls TO authenticated;

DROP POLICY IF EXISTS calls_select_participants ON public.calls;
CREATE POLICY calls_select_participants ON public.calls
  FOR SELECT TO authenticated
  USING (auth.uid() = caller_id OR auth.uid() = callee_id);
-- No INSERT/UPDATE/DELETE policy: every write goes through start_call / update_call.

-- ---------------------------------------------------------------- call_signals
CREATE TABLE IF NOT EXISTS public.call_signals (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  call_id    uuid NOT NULL REFERENCES public.calls(id) ON DELETE CASCADE,
  sender_id  uuid NOT NULL DEFAULT auth.uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind       text NOT NULL CHECK (kind IN ('offer', 'answer', 'candidate')),
  payload    jsonb NOT NULL CHECK (octet_length(payload::text) < 20000),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX IF NOT EXISTS call_signals_call_idx ON public.call_signals (call_id, created_at);

ALTER TABLE public.call_signals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.call_signals FROM anon, authenticated;
GRANT SELECT, INSERT ON public.call_signals TO authenticated;

DROP POLICY IF EXISTS call_signals_select_participants ON public.call_signals;
CREATE POLICY call_signals_select_participants ON public.call_signals
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.calls c
                 WHERE c.id = call_id AND (auth.uid() = c.caller_id OR auth.uid() = c.callee_id)));

DROP POLICY IF EXISTS call_signals_insert_participants ON public.call_signals;
CREATE POLICY call_signals_insert_participants ON public.call_signals
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = auth.uid()
    AND EXISTS (SELECT 1 FROM public.calls c
                WHERE c.id = call_id
                  AND c.status IN ('ringing', 'accepted')
                  AND (auth.uid() = c.caller_id OR auth.uid() = c.callee_id))
  );

-- Flood guard: a normal call exchanges 1 offer, 1 answer and a few dozen candidates.
CREATE OR REPLACE FUNCTION public.call_signals_limit()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF (SELECT count(*) FROM call_signals WHERE call_id = new.call_id) >= 300 THEN
    RAISE EXCEPTION 'too many signals for this call';
  END IF;
  RETURN new;
END;
$$;
DROP TRIGGER IF EXISTS call_signals_limit_trg ON public.call_signals;
CREATE TRIGGER call_signals_limit_trg BEFORE INSERT ON public.call_signals
  FOR EACH ROW EXECUTE FUNCTION public.call_signals_limit();

-- ---------------------------------------------------------------- helpers
-- Closes a call and leaves a "missed call" notification for the callee when relevant.
CREATE OR REPLACE FUNCTION public.close_call(c public.calls, new_status text)
RETURNS public.calls LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE r public.calls;
BEGIN
  UPDATE calls SET status = new_status, ended_at = now()
  WHERE id = c.id AND status IN ('ringing', 'accepted')
  RETURNING * INTO r;
  IF r.id IS NULL THEN
    SELECT * INTO r FROM calls WHERE id = c.id;
    RETURN r;
  END IF;
  -- SDP and ICE candidates contain network addresses: drop them as soon as the call is over.
  DELETE FROM call_signals WHERE call_id = r.id;
  IF new_status IN ('missed', 'canceled') AND c.status = 'ringing' THEN
    INSERT INTO notifications (user_id, actor_id, kind, conversation_id, body)
    VALUES (r.callee_id, r.caller_id, 'call', r.conversation_id,
            CASE WHEN r.kind = 'video' THEN 'Appel vidéo manqué' ELSE 'Appel vocal manqué' END);
  END IF;
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.close_call(public.calls, text) FROM PUBLIC, anon, authenticated;

-- Expires calls whose device vanished (ringing > 45 s, or no heartbeat for 90 s while connected).
CREATE OR REPLACE FUNCTION public.expire_stale_calls(who uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE c public.calls;
BEGIN
  FOR c IN SELECT * FROM calls
           WHERE (caller_id = who OR callee_id = who)
             AND ((status = 'ringing' AND created_at < now() - interval '45 seconds')
               OR (status = 'accepted' AND heartbeat_at < now() - interval '90 seconds'))
  LOOP
    PERFORM close_call(c, CASE WHEN c.status = 'ringing' THEN 'missed' ELSE 'ended' END);
  END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION public.expire_stale_calls(uuid) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------- start_call
CREATE OR REPLACE FUNCTION public.start_call(callee uuid, call_kind text)
RETURNS public.calls LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  conv uuid;
  r public.calls;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF callee IS NULL OR callee = me THEN RAISE EXCEPTION 'invalid callee'; END IF;
  IF call_kind NOT IN ('audio', 'video') THEN RAISE EXCEPTION 'invalid call kind'; END IF;
  IF NOT EXISTS (SELECT 1 FROM profiles WHERE id = callee) THEN RAISE EXCEPTION 'call unavailable'; END IF;
  IF is_blocked_between(me, callee) THEN RAISE EXCEPTION 'call unavailable'; END IF;

  -- Anti-harassment: you can only call someone who follows you or who already wrote to you.
  IF NOT EXISTS (SELECT 1 FROM follows WHERE follower_id = callee AND following_id = me)
     AND NOT EXISTS (
       SELECT 1 FROM messages m
       JOIN conversation_members a ON a.conversation_id = m.conversation_id AND a.user_id = me
       WHERE m.sender_id = callee)
  THEN
    RAISE EXCEPTION 'call not allowed: this person must follow you or have written to you first';
  END IF;

  -- Rate limits.
  IF (SELECT count(*) FROM calls WHERE caller_id = me AND created_at > now() - interval '10 minutes') >= 15 THEN
    RAISE EXCEPTION 'too many calls, try again later';
  END IF;
  IF (SELECT count(*) FROM calls WHERE caller_id = me AND callee_id = callee
        AND status IN ('missed', 'declined', 'canceled', 'busy')
        AND created_at > now() - interval '10 minutes') >= 3 THEN
    RAISE EXCEPTION 'too many unanswered calls to this person, try again later';
  END IF;

  PERFORM expire_stale_calls(me);
  PERFORM expire_stale_calls(callee);

  IF EXISTS (SELECT 1 FROM calls WHERE (caller_id = me OR callee_id = me) AND status IN ('ringing', 'accepted')) THEN
    RAISE EXCEPTION 'you are already in a call';
  END IF;

  conv := get_or_create_direct_conversation(callee);

  IF EXISTS (SELECT 1 FROM calls WHERE (caller_id = callee OR callee_id = callee) AND status IN ('ringing', 'accepted')) THEN
    INSERT INTO calls (conversation_id, caller_id, callee_id, kind, status, ended_at)
    VALUES (conv, me, callee, call_kind, 'busy', now())
    RETURNING * INTO r;
    RETURN r;
  END IF;

  INSERT INTO calls (conversation_id, caller_id, callee_id, kind)
  VALUES (conv, me, callee, call_kind)
  RETURNING * INTO r;
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.start_call(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.start_call(uuid, text) TO authenticated;

-- ---------------------------------------------------------------- update_call
-- action: accept | decline | cancel | missed | busy | end | fail | heartbeat
CREATE OR REPLACE FUNCTION public.update_call(target_call uuid, action text)
RETURNS public.calls LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  c public.calls;
  r public.calls;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO c FROM calls WHERE id = target_call FOR UPDATE;
  IF c.id IS NULL OR (me <> c.caller_id AND me <> c.callee_id) THEN RAISE EXCEPTION 'call not found'; END IF;

  -- Already finished: idempotent, return the final state.
  IF c.status NOT IN ('ringing', 'accepted') THEN RETURN c; END IF;

  CASE action
    WHEN 'accept' THEN
      IF me <> c.callee_id OR c.status <> 'ringing' THEN RETURN c; END IF;
      IF c.created_at < now() - interval '45 seconds' THEN RETURN close_call(c, 'missed'); END IF;
      UPDATE calls SET status = 'accepted', answered_at = now(), heartbeat_at = now()
      WHERE id = c.id RETURNING * INTO r;
      RETURN r;
    WHEN 'decline' THEN
      IF me <> c.callee_id OR c.status <> 'ringing' THEN RETURN c; END IF;
      RETURN close_call(c, 'declined');
    WHEN 'busy' THEN
      IF me <> c.callee_id OR c.status <> 'ringing' THEN RETURN c; END IF;
      RETURN close_call(c, 'busy');
    WHEN 'cancel' THEN
      IF me <> c.caller_id OR c.status <> 'ringing' THEN RETURN c; END IF;
      RETURN close_call(c, 'canceled');
    WHEN 'missed' THEN
      IF c.status <> 'ringing' THEN RETURN c; END IF;
      RETURN close_call(c, 'missed');
    WHEN 'end' THEN
      IF c.status = 'ringing' THEN
        RETURN close_call(c, CASE WHEN me = c.caller_id THEN 'canceled' ELSE 'declined' END);
      END IF;
      RETURN close_call(c, 'ended');
    WHEN 'fail' THEN
      RETURN close_call(c, 'failed');
    WHEN 'heartbeat' THEN
      IF c.status <> 'accepted' THEN RETURN c; END IF;
      UPDATE calls SET heartbeat_at = now() WHERE id = c.id RETURNING * INTO r;
      RETURN r;
    ELSE
      RAISE EXCEPTION 'invalid action';
  END CASE;
END;
$$;
REVOKE ALL ON FUNCTION public.update_call(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_call(uuid, text) TO authenticated;

-- ---------------------------------------------------------------- blocking ends calls
CREATE OR REPLACE FUNCTION public.on_block_end_calls()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE c public.calls;
BEGIN
  FOR c IN SELECT * FROM calls
           WHERE status IN ('ringing', 'accepted')
             AND ((caller_id = new.blocker_id AND callee_id = new.blocked_id)
               OR (caller_id = new.blocked_id AND callee_id = new.blocker_id))
  LOOP
    UPDATE calls SET status = 'ended', ended_at = now() WHERE id = c.id;
    DELETE FROM call_signals WHERE call_id = c.id;
  END LOOP;
  RETURN new;
END;
$$;
DROP TRIGGER IF EXISTS blocks_end_calls_trg ON public.blocks;
CREATE TRIGGER blocks_end_calls_trg AFTER INSERT ON public.blocks
  FOR EACH ROW EXECUTE FUNCTION public.on_block_end_calls();

-- ---------------------------------------------------------------- push tokens
CREATE TABLE IF NOT EXISTS public.push_tokens (
  token       text PRIMARY KEY CHECK (char_length(token) BETWEEN 32 AND 200 AND token ~ '^[0-9a-f]+$'),
  user_id     uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind        text NOT NULL CHECK (kind IN ('apns', 'voip')),
  environment text NOT NULL CHECK (environment IN ('sandbox', 'production')),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS push_tokens_user_idx ON public.push_tokens (user_id);

ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.push_tokens FROM anon, authenticated;
GRANT SELECT, DELETE ON public.push_tokens TO authenticated;

DROP POLICY IF EXISTS push_tokens_own_select ON public.push_tokens;
CREATE POLICY push_tokens_own_select ON public.push_tokens
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS push_tokens_own_delete ON public.push_tokens;
CREATE POLICY push_tokens_own_delete ON public.push_tokens
  FOR DELETE TO authenticated USING (user_id = auth.uid());

-- A device token belongs to whoever is signed in on that device right now.
CREATE OR REPLACE FUNCTION public.register_push_token(push_token text, token_kind text, env text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF (SELECT count(*) FROM push_tokens WHERE user_id = me) >= 10 THEN
    DELETE FROM push_tokens WHERE token IN
      (SELECT token FROM push_tokens WHERE user_id = me ORDER BY updated_at ASC LIMIT 1);
  END IF;
  INSERT INTO push_tokens (token, user_id, kind, environment, updated_at)
  VALUES (lower(push_token), me, token_kind, env, now())
  ON CONFLICT (token) DO UPDATE
    SET user_id = excluded.user_id, kind = excluded.kind, environment = excluded.environment, updated_at = now();
END;
$$;
REVOKE ALL ON FUNCTION public.register_push_token(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_push_token(text, text, text) TO authenticated;

-- ---------------------------------------------------------------- realtime
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'calls') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.calls;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'call_signals') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.call_signals;
  END IF;
END;
$$;
