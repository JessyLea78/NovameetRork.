-- 37 : ouverture publique des LIVE (gratuits, sans Premium/certification/abonnés minimum).
-- Hôte et co-animateurs : 18 ans et plus (date de naissance privée). L'interrupteur OWNER reste feature_flags.live.
CREATE OR REPLACE FUNCTION public.start_live(p_title text, p_kind text, p_cohost_ids uuid[])
 RETURNS lives
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- Protection des mineurs : diffuser (ou co-animer) un LIVE est réservé aux 18 ans et plus.
  IF NOT public.is_owner(me) AND coalesce((SELECT birth_date FROM private_profiles WHERE id = me) > (current_date - interval '18 years'), true) THEN
    RAISE EXCEPTION 'live_adults_only' USING ERRCODE = '42501';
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
      IF c = me OR coalesce((SELECT is_editorial FROM profiles WHERE id = c), true)
         OR coalesce((SELECT birth_date FROM private_profiles WHERE id = c) > (current_date - interval '18 years'), true) THEN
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
END $function$;

UPDATE feature_flags SET enabled = true WHERE key = 'live';
