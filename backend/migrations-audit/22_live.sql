-- 2026-12-15 — LIVE individuels et collectifs : mesh WebRTC gratuit (voir Live/LiveWebRTC.swift).
-- Additive only : nouvelles tables/fonctions, aucun changement aux tables existantes.
-- ROLLBACK (commenté, à exécuter manuellement si besoin) :
--   DROP TRIGGER IF EXISTS live_participants_guard_trg ON public.live_participants;
--   DROP FUNCTION IF EXISTS public.live_participants_guard();
--   DROP FUNCTION IF EXISTS public.start_live(text,text,uuid[]);
--   DROP FUNCTION IF EXISTS public.join_live(uuid);
--   DROP FUNCTION IF EXISTS public.end_live(uuid);
--   DROP FUNCTION IF EXISTS public.leave_live(uuid);
--   DROP FUNCTION IF EXISTS public.moderate_live(uuid,uuid,text);
--   DROP TABLE IF EXISTS public.live_signals, public.live_bans, public.live_reactions,
--     public.live_comments, public.live_participants, public.lives;
--   DELETE FROM public.feature_flags WHERE key = 'live';
--   (retirer aussi ces tables de la publication supabase_realtime)

CREATE TABLE IF NOT EXISTS public.lives (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  host_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 120),
  kind text NOT NULL DEFAULT 'individual' CHECK (kind IN ('individual','collective')),
  status text NOT NULL DEFAULT 'live' CHECK (status IN ('live','ended')),
  comments_enabled boolean NOT NULL DEFAULT true,
  max_viewers int NOT NULL DEFAULT 20 CHECK (max_viewers BETWEEN 1 AND 20),
  started_at timestamptz NOT NULL DEFAULT now(),
  ended_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS lives_live_idx ON public.lives (started_at DESC) WHERE status = 'live';
CREATE INDEX IF NOT EXISTS lives_host_idx ON public.lives (host_id, started_at DESC);

CREATE TABLE IF NOT EXISTS public.live_participants (
  live_id uuid NOT NULL REFERENCES public.lives(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('host','cohost','viewer')),
  status text NOT NULL DEFAULT 'joined' CHECK (status IN ('invited','joined','left','removed')),
  comments_muted boolean NOT NULL DEFAULT false,
  joined_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (live_id, user_id)
);
CREATE INDEX IF NOT EXISTS live_participants_live_idx ON public.live_participants (live_id, role, status);

CREATE TABLE IF NOT EXISTS public.live_bans (
  live_id uuid NOT NULL REFERENCES public.lives(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  banned_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (live_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.live_comments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  live_id uuid NOT NULL REFERENCES public.lives(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 500),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS live_comments_live_idx ON public.live_comments (live_id, created_at);

CREATE TABLE IF NOT EXISTS public.live_reactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  live_id uuid NOT NULL REFERENCES public.lives(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  emoji text NOT NULL CHECK (emoji IN ('❤️','🔥','👏','😂','😮')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS live_reactions_live_idx ON public.live_reactions (live_id, created_at);

-- Signalisation WebRTC (SDP/ICE), comme call_signals : de/pour chaque paire d'utilisateurs.
CREATE TABLE IF NOT EXISTS public.live_signals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  live_id uuid NOT NULL REFERENCES public.lives(id) ON DELETE CASCADE,
  from_user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  to_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('offer','answer','candidate')),
  payload jsonb NOT NULL CHECK (octet_length(payload::text) < 20000),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (from_user_id <> to_user_id)
);
CREATE INDEX IF NOT EXISTS live_signals_live_idx ON public.live_signals (live_id, created_at);

-- Anti-flood : mesh 1 hôte (+3 co-animateurs) x 20 spectateurs reste très en dessous.
CREATE OR REPLACE FUNCTION public.live_signals_limit()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF (SELECT count(*) FROM live_signals WHERE live_id = new.live_id) >= 4000 THEN
    RAISE EXCEPTION 'too many signals for this live';
  END IF;
  RETURN new;
END $$;
DROP TRIGGER IF EXISTS live_signals_limit_trg ON public.live_signals;
CREATE TRIGGER live_signals_limit_trg BEFORE INSERT ON public.live_signals
  FOR EACH ROW EXECUTE FUNCTION public.live_signals_limit();

-- Garde participants : seul l'hôte modère autrui ; un participant ne peut que quitter
-- (et jamais changer son rôle). Les RPC SECURITY DEFINER passent par auth.uid() = hôte.
CREATE OR REPLACE FUNCTION public.live_participants_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE h uuid;
BEGIN
  SELECT host_id INTO h FROM lives WHERE id = NEW.live_id;
  IF auth.uid() IS NULL OR coalesce(auth.role(),'') = 'service_role' THEN RETURN NEW; END IF;
  IF NEW.role IS DISTINCT FROM OLD.role OR NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.live_id IS DISTINCT FROM OLD.live_id THEN
    RAISE EXCEPTION 'live participant role is immutable' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() = h THEN RETURN NEW; END IF;
  IF auth.uid() = OLD.user_id AND NEW.status IN ('left') AND OLD.status = 'joined'
     AND NEW.comments_muted = OLD.comments_muted THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
END $$;
DROP TRIGGER IF EXISTS live_participants_guard_trg ON public.live_participants;
CREATE TRIGGER live_participants_guard_trg BEFORE UPDATE ON public.live_participants
  FOR EACH ROW EXECUTE FUNCTION public.live_participants_guard();

-- RLS ---------------------------------------------------------------------------
ALTER TABLE public.lives ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_bans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_reactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_signals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.lives, public.live_participants, public.live_bans,
  public.live_comments, public.live_reactions, public.live_signals FROM anon, authenticated;
GRANT SELECT ON public.lives, public.live_participants, public.live_comments, public.live_reactions TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.live_bans TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.live_comments TO authenticated;
GRANT SELECT, INSERT ON public.live_reactions TO authenticated;
GRANT SELECT, INSERT ON public.live_signals TO authenticated;
GRANT UPDATE ON public.lives, public.live_participants TO authenticated;

DROP POLICY IF EXISTS lives_select_all ON public.lives;
CREATE POLICY lives_select_all ON public.lives FOR SELECT TO authenticated USING (true);
-- Direct write réservé à l'hôte (bascule commentaires) ; terminer passe par end_live.
DROP POLICY IF EXISTS lives_update_host ON public.lives;
CREATE POLICY lives_update_host ON public.lives FOR UPDATE TO authenticated
  USING (host_id = auth.uid()) WITH CHECK (host_id = auth.uid());

DROP POLICY IF EXISTS live_participants_select ON public.live_participants;
CREATE POLICY live_participants_select ON public.live_participants FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id));
DROP POLICY IF EXISTS live_participants_update ON public.live_participants;
CREATE POLICY live_participants_update ON public.live_participants FOR UPDATE TO authenticated
  USING (auth.uid() = user_id OR EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.host_id = auth.uid()))
  WITH CHECK (auth.uid() = user_id OR EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.host_id = auth.uid()));

DROP POLICY IF EXISTS live_bans_select ON public.live_bans;
CREATE POLICY live_bans_select ON public.live_bans FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.host_id = auth.uid()));
DROP POLICY IF EXISTS live_bans_insert_host ON public.live_bans;
CREATE POLICY live_bans_insert_host ON public.live_bans FOR INSERT TO authenticated
  WITH CHECK (banned_by = auth.uid() AND EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.host_id = auth.uid()));
DROP POLICY IF EXISTS live_bans_delete_host ON public.live_bans;
CREATE POLICY live_bans_delete_host ON public.live_bans FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.host_id = auth.uid()));

DROP POLICY IF EXISTS live_comments_select ON public.live_comments;
CREATE POLICY live_comments_select ON public.live_comments FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id));
DROP POLICY IF EXISTS live_comments_insert ON public.live_comments;
CREATE POLICY live_comments_insert ON public.live_comments FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.status = 'live')
    AND NOT EXISTS (SELECT 1 FROM public.live_bans b WHERE b.live_id = live_comments.live_id AND b.user_id = auth.uid())
    AND EXISTS (
      SELECT 1 FROM public.live_participants p
      JOIN public.lives l ON l.id = p.live_id
      WHERE p.live_id = live_comments.live_id AND p.user_id = auth.uid() AND p.status = 'joined'
        AND NOT (p.comments_muted AND p.role = 'viewer')
        AND (l.comments_enabled OR p.role IN ('host','cohost'))
    )
  );
DROP POLICY IF EXISTS live_comments_delete ON public.live_comments;
CREATE POLICY live_comments_delete ON public.live_comments FOR DELETE TO authenticated
  USING (user_id = auth.uid() OR EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.host_id = auth.uid()));

DROP POLICY IF EXISTS live_reactions_select ON public.live_reactions;
CREATE POLICY live_reactions_select ON public.live_reactions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id));
DROP POLICY IF EXISTS live_reactions_insert ON public.live_reactions;
CREATE POLICY live_reactions_insert ON public.live_reactions FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.status = 'live')
    AND NOT EXISTS (SELECT 1 FROM public.live_bans b WHERE b.live_id = live_reactions.live_id AND b.user_id = auth.uid())
    AND EXISTS (SELECT 1 FROM public.live_participants p
                WHERE p.live_id = live_reactions.live_id AND p.user_id = auth.uid() AND p.status = 'joined')
  );

DROP POLICY IF EXISTS live_signals_select ON public.live_signals;
CREATE POLICY live_signals_select ON public.live_signals FOR SELECT TO authenticated
  USING (from_user_id = auth.uid() OR to_user_id = auth.uid());
DROP POLICY IF EXISTS live_signals_insert ON public.live_signals;
CREATE POLICY live_signals_insert ON public.live_signals FOR INSERT TO authenticated
  WITH CHECK (
    from_user_id = auth.uid()
    AND EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.status = 'live')
    AND EXISTS (SELECT 1 FROM public.live_participants p WHERE p.live_id = live_signals.live_id AND p.user_id = auth.uid() AND p.status = 'joined')
    AND EXISTS (SELECT 1 FROM public.live_participants p WHERE p.live_id = live_signals.live_id AND p.user_id = to_user_id AND p.status = 'joined')
  );

-- RPCs --------------------------------------------------------------------------
INSERT INTO public.feature_flags(key, enabled, note) VALUES ('live', false, 'LIVE mesh WebRTC gratuit (max 20 spectateurs)')
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.start_live(p_title text, p_kind text, p_cohost_ids uuid[])
RETURNS public.lives LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  r public.lives;
  c uuid;
  n int := 0;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF NOT public.is_owner(me) AND NOT coalesce((SELECT enabled FROM feature_flags WHERE key = 'live'), false) THEN
    RAISE EXCEPTION 'live_not_enabled' USING ERRCODE = '42501';
  END IF;
  IF p_kind NOT IN ('individual','collective') THEN RAISE EXCEPTION 'invalid live kind'; END IF;
  -- Les identités éditoriales (managées) ne peuvent pas passer en LIVE.
  IF coalesce((SELECT is_editorial FROM profiles WHERE id = me), true) THEN
    RAISE EXCEPTION 'editorial_cannot_go_live' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM lives WHERE host_id = me AND status = 'live') THEN
    RAISE EXCEPTION 'already_live';
  END IF;
  IF (SELECT count(*) FROM lives WHERE host_id = me AND started_at > now() - interval '1 hour') >= 5 THEN
    RAISE EXCEPTION 'too many lives, try again later';
  END IF;
  IF p_kind = 'collective' THEN
    IF coalesce(array_length(p_cohost_ids, 1), 0) > 3 THEN RAISE EXCEPTION 'too_many_cohosts'; END IF;
    FOREACH c IN ARRAY coalesce(p_cohost_ids, '{}'::uuid[]) LOOP
      n := n + 1;
      IF c = me OR coalesce((SELECT is_editorial FROM profiles WHERE id = c), true) THEN
        RAISE EXCEPTION 'invalid_cohost' USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END IF;
  INSERT INTO lives(host_id, title, kind) VALUES (me, btrim(p_title), p_kind) RETURNING * INTO r;
  INSERT INTO live_participants(live_id, user_id, role, status) VALUES (r.id, me, 'host', 'joined');
  IF p_kind = 'collective' THEN
    FOREACH c IN ARRAY coalesce(p_cohost_ids, '{}'::uuid[]) LOOP
      INSERT INTO live_participants(live_id, user_id, role, status) VALUES (r.id, c, 'cohost', 'invited')
      ON CONFLICT (live_id, user_id) DO NOTHING;
    END LOOP;
  END IF;
  RETURN r;
END $$;
REVOKE ALL ON FUNCTION public.start_live(text, text, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.start_live(text, text, uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.join_live(p_live uuid)
RETURNS public.lives LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  r public.lives;
  p public.live_participants;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO r FROM lives WHERE id = p_live FOR UPDATE;
  IF r.id IS NULL OR r.status <> 'live' THEN RAISE EXCEPTION 'live_not_live'; END IF;
  IF EXISTS (SELECT 1 FROM live_bans WHERE live_id = p_live AND user_id = me) THEN
    RAISE EXCEPTION 'banned_from_live' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO p FROM live_participants WHERE live_id = p_live AND user_id = me;
  IF p.live_id IS NOT NULL THEN
    IF p.status = 'removed' THEN RAISE EXCEPTION 'removed_from_live' USING ERRCODE = '42501'; END IF;
    IF p.role IN ('host','cohost') AND coalesce((SELECT is_editorial FROM profiles WHERE id = me), true) THEN
      RAISE EXCEPTION 'editorial_cannot_go_live' USING ERRCODE = '42501';
    END IF;
    IF p.status <> 'joined' THEN
      UPDATE live_participants SET status = 'joined', joined_at = now()
      WHERE live_id = p_live AND user_id = me;
    END IF;
    RETURN r;
  END IF;
  IF (SELECT count(*) FROM live_participants WHERE live_id = p_live AND role = 'viewer' AND status = 'joined') >= r.max_viewers THEN
    RAISE EXCEPTION 'live_full';
  END IF;
  INSERT INTO live_participants(live_id, user_id, role, status) VALUES (p_live, me, 'viewer', 'joined');
  RETURN r;
END $$;
REVOKE ALL ON FUNCTION public.join_live(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.join_live(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.end_live(p_live uuid)
RETURNS public.lives LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); r public.lives;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO r FROM lives WHERE id = p_live FOR UPDATE;
  IF r.id IS NULL OR r.host_id <> me THEN RAISE EXCEPTION 'live_not_found' USING ERRCODE = '42501'; END IF;
  IF r.status = 'ended' THEN RETURN r; END IF;
  UPDATE lives SET status = 'ended', ended_at = now() WHERE id = p_live RETURNING * INTO r;
  DELETE FROM live_signals WHERE live_id = p_live;
  RETURN r;
END $$;
REVOKE ALL ON FUNCTION public.end_live(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.end_live(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.leave_live(p_live uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); r public.lives;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO r FROM lives WHERE id = p_live;
  IF r.id IS NULL THEN RETURN; END IF;
  IF r.host_id = me THEN PERFORM end_live(p_live); RETURN; END IF;
  UPDATE live_participants SET status = 'left'
  WHERE live_id = p_live AND user_id = me AND status = 'joined';
END $$;
REVOKE ALL ON FUNCTION public.leave_live(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.leave_live(uuid) TO authenticated;

-- action : ban | remove | mute_comments | unmute_comments (hôte uniquement)
CREATE OR REPLACE FUNCTION public.moderate_live(p_live uuid, p_user uuid, p_action text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE me uuid := auth.uid(); h uuid;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT host_id INTO h FROM lives WHERE id = p_live;
  IF h IS NULL OR h <> me THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF p_user = me THEN RAISE EXCEPTION 'cannot_moderate_host'; END IF;
  CASE p_action
    WHEN 'ban' THEN
      INSERT INTO live_bans(live_id, user_id, banned_by) VALUES (p_live, p_user, me)
      ON CONFLICT (live_id, user_id) DO NOTHING;
      UPDATE live_participants SET status = 'removed', comments_muted = true
      WHERE live_id = p_live AND user_id = p_user;
    WHEN 'remove' THEN
      UPDATE live_participants SET status = 'removed'
      WHERE live_id = p_live AND user_id = p_user;
    WHEN 'mute_comments' THEN
      UPDATE live_participants SET comments_muted = true
      WHERE live_id = p_live AND user_id = p_user;
    WHEN 'unmute_comments' THEN
      UPDATE live_participants SET comments_muted = false
      WHERE live_id = p_live AND user_id = p_user;
    ELSE RAISE EXCEPTION 'invalid moderation action';
  END CASE;
END $$;
REVOKE ALL ON FUNCTION public.moderate_live(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.moderate_live(uuid, uuid, text) TO authenticated;

-- Realtime ----------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['lives','live_participants','live_comments','live_reactions','live_bans','live_signals'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = t) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;
