-- Migration 63 (proposed): expand the broadcast stage to seven broadcasters total.
-- The host + at most six cohosts are on-camera broadcasters; ordinary viewers remain
-- governed by lives.max_viewers. Replaces only RPC definitions from migrations 37/44.
-- No user rows, posts, comments, invitations, media paths, or Storage objects are changed.
-- Apply only after production audit confirms baseline through 55 and reviewed migrations 56-62.
BEGIN;
DO $preflight$
BEGIN
  IF to_regclass('public.lives') IS NULL OR to_regclass('public.live_participants') IS NULL
     OR to_regclass('public.live_invitations') IS NULL
     OR to_regclass('public.private_profiles') IS NULL
     OR to_regprocedure('public.start_live(text,text,uuid[])') IS NULL
     OR to_regprocedure('public.invite_to_live(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.respond_live_invitation(uuid,boolean)') IS NULL
     OR to_regprocedure('public.live_cohost_count(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION 'migration 63 preflight: LIVE schema does not match the reviewed migration 44 baseline';
  END IF;
  IF position('>= 3' IN pg_get_functiondef('public.invite_to_live(uuid,uuid,text)'::regprocedure)) = 0
     OR position('>= 3' IN pg_get_functiondef('public.respond_live_invitation(uuid,boolean)'::regprocedure)) = 0
     OR position('> 3' IN pg_get_functiondef('public.start_live(text,text,uuid[])'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'migration 63 preflight: LIVE limits differ from reviewed three-cohost definitions; inspect before applying';
  END IF;
END;
$preflight$;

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
    IF coalesce(array_length(p_cohost_ids, 1), 0) > 6 THEN RAISE EXCEPTION 'too_many_cohosts'; END IF;
    IF cardinality(ARRAY(SELECT DISTINCT member_id FROM unnest(coalesce(p_cohost_ids, '{}'::uuid[])) AS ids(member_id)))
       <> cardinality(coalesce(p_cohost_ids, '{}'::uuid[])) THEN
      RAISE EXCEPTION 'invalid_cohost' USING ERRCODE = '42501';
    END IF;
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

CREATE OR REPLACE FUNCTION public.invite_to_live(p_live uuid, p_user uuid, p_role text)
RETURNS public.live_invitations
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  lv public.lives;
  r public.live_invitations;
  part public.live_participants;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF p_role NOT IN ('viewer', 'cohost') THEN RAISE EXCEPTION 'invalid_role'; END IF;
  IF p_user IS NULL OR p_user = me THEN RAISE EXCEPTION 'invalid_invitee' USING ERRCODE = '42501'; END IF;

  SELECT * INTO lv FROM public.lives WHERE id = p_live FOR UPDATE;
  IF lv.id IS NULL OR lv.status <> 'live' THEN RAISE EXCEPTION 'live_not_live'; END IF;

  -- Seul l'hôte ou un co-animateur déjà rejoint peut inviter.
  IF lv.host_id <> me AND NOT EXISTS (
    SELECT 1 FROM public.live_participants
    WHERE live_id = p_live AND user_id = me AND role = 'cohost' AND status = 'joined'
  ) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user) THEN
    RAISE EXCEPTION 'user_not_found' USING ERRCODE = '42501';
  END IF;
  IF public.is_blocked_between(me, p_user) OR public.is_blocked_between(lv.host_id, p_user) THEN
    RAISE EXCEPTION 'blocked' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.live_bans WHERE live_id = p_live AND user_id = p_user) THEN
    RAISE EXCEPTION 'banned_from_live' USING ERRCODE = '42501';
  END IF;
  -- 18+ pour les deux rôles (miroir live_adults_only, date NULL refusée).
  IF NOT public.live_invitee_is_adult(p_user) THEN
    RAISE EXCEPTION 'invitee_not_eligible' USING ERRCODE = '42501';
  END IF;
  IF p_role = 'cohost' AND coalesce((SELECT is_editorial FROM public.profiles WHERE id = p_user), true) THEN
    RAISE EXCEPTION 'invitee_not_eligible' USING ERRCODE = '42501';
  END IF;

  -- Les invitations en attente expirées de ce couple sont soldées avant le contrôle de doublon.
  UPDATE public.live_invitations SET status = 'expired', responded_at = now()
  WHERE live_id = p_live AND invitee_id = p_user AND status = 'pending' AND expires_at <= now();

  IF EXISTS (SELECT 1 FROM public.live_invitations
             WHERE live_id = p_live AND invitee_id = p_user AND status = 'pending') THEN
    RAISE EXCEPTION 'already_invited';
  END IF;

  SELECT * INTO part FROM public.live_participants WHERE live_id = p_live AND user_id = p_user;
  IF part.live_id IS NOT NULL THEN
    IF part.status = 'removed' THEN RAISE EXCEPTION 'removed_from_live' USING ERRCODE = '42501'; END IF;
    IF part.role = 'host' THEN RAISE EXCEPTION 'already_participant'; END IF;
    IF part.status = 'joined' AND part.role = p_role THEN RAISE EXCEPTION 'already_participant'; END IF;
    IF part.status = 'joined' AND p_role = 'viewer' THEN RAISE EXCEPTION 'already_participant'; END IF;
    IF part.status = 'invited' THEN RAISE EXCEPTION 'already_invited'; END IF;
    -- joined viewer -> cohost (promotion) et left/declined -> nouvelle invitation : autorisés.
  END IF;

  IF p_role = 'cohost' AND public.live_cohost_count(p_live, p_user) >= 6 THEN
    RAISE EXCEPTION 'too_many_cohosts';
  END IF;

  -- Anti-abus : 20 invitations par heure et par LIVE.
  IF (SELECT count(*) FROM public.live_invitations
      WHERE live_id = p_live AND created_at > now() - interval '1 hour') >= 20 THEN
    RAISE EXCEPTION 'too_many_invitations';
  END IF;

  INSERT INTO public.live_invitations (live_id, inviter_id, invitee_id, role)
  VALUES (p_live, me, p_user, p_role) RETURNING * INTO r;

  -- Notification in-app (même mécanisme que live_cohost, migration 41) :
  -- l'app appelle ensuite l'edge function `push` avec { live_id, invitation_id }.
  INSERT INTO public.notifications (user_id, actor_id, kind, live_id, body)
  SELECT p_user, me, 'live_invite', p_live,
    CASE WHEN p_role = 'cohost'
      THEN 'vous invite comme co-animateur : ' || left(coalesce(lv.title, ''), 70)
      ELSE 'vous invite à rejoindre son LIVE : ' || left(coalesce(lv.title, ''), 70)
    END
  FROM public.private_profiles pp
  WHERE pp.id = p_user AND coalesce(pp.notify_live, true);

  RETURN r;
END $$;

CREATE OR REPLACE FUNCTION public.respond_live_invitation(p_id uuid, p_accept boolean)
RETURNS public.live_invitations
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  r public.live_invitations;
  lv public.lives;
  part public.live_participants;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO r FROM public.live_invitations WHERE id = p_id FOR UPDATE;
  IF r.id IS NULL THEN RAISE EXCEPTION 'invitation_not_found' USING ERRCODE = '42501'; END IF;
  IF r.invitee_id <> me THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF r.status = 'expired' THEN RAISE EXCEPTION 'invitation_expired'; END IF;
  IF r.status <> 'pending' THEN RAISE EXCEPTION 'invitation_not_pending'; END IF;

  SELECT * INTO lv FROM public.lives WHERE id = r.live_id FOR UPDATE;
  IF lv.id IS NULL OR lv.status <> 'live' THEN
    -- Expiration calculée à la lecture : un LIVE terminé solde l'invitation.
    UPDATE public.live_invitations SET status = 'expired', responded_at = now() WHERE id = p_id;
    RAISE EXCEPTION 'live_not_live';
  END IF;
  IF r.expires_at <= now() THEN
    UPDATE public.live_invitations SET status = 'expired', responded_at = now() WHERE id = p_id;
    RAISE EXCEPTION 'invitation_expired';
  END IF;

  IF NOT p_accept THEN
    UPDATE public.live_invitations SET status = 'declined', responded_at = now()
    WHERE id = p_id RETURNING * INTO r;
    RETURN r;
  END IF;

  IF public.is_blocked_between(r.inviter_id, me) OR public.is_blocked_between(lv.host_id, me) THEN
    RAISE EXCEPTION 'blocked' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.live_bans WHERE live_id = r.live_id AND user_id = me) THEN
    RAISE EXCEPTION 'banned_from_live' USING ERRCODE = '42501';
  END IF;
  IF NOT public.live_invitee_is_adult(me) THEN
    RAISE EXCEPTION 'invitee_not_eligible' USING ERRCODE = '42501';
  END IF;
  IF r.role = 'cohost'
     AND coalesce((SELECT is_editorial FROM public.profiles WHERE id = me), true) THEN
    RAISE EXCEPTION 'invitee_not_eligible' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO part FROM public.live_participants WHERE live_id = r.live_id AND user_id = me;
  IF part.live_id IS NOT NULL AND part.status = 'removed' THEN
    RAISE EXCEPTION 'removed_from_live' USING ERRCODE = '42501';
  END IF;
  IF part.live_id IS NOT NULL AND part.role = 'host' THEN
    RAISE EXCEPTION 'already_participant';
  END IF;

  IF r.role = 'cohost' AND public.live_cohost_count(r.live_id, me) >= 6
     AND NOT (part.live_id IS NOT NULL AND part.role = 'cohost' AND part.status IN ('invited', 'joined')) THEN
    RAISE EXCEPTION 'too_many_cohosts';
  END IF;
  IF r.role = 'viewer'
     AND NOT (part.live_id IS NOT NULL AND part.role = 'viewer' AND part.status = 'joined')
     AND (SELECT count(*) FROM public.live_participants
          WHERE live_id = r.live_id AND role = 'viewer' AND status = 'joined') >= lv.max_viewers THEN
    RAISE EXCEPTION 'live_full';
  END IF;

  -- Activation sans doublon. La garde live_participants n'autorise en UPDATE direct
  -- que invited->joined/declined et joined->left : pour un changement de rôle ou un
  -- retour après left/declined on remplace la ligne (la clé est (live_id, user_id)).
  IF part.live_id IS NULL THEN
    INSERT INTO public.live_participants (live_id, user_id, role, status)
    VALUES (r.live_id, me, r.role, 'joined');
  ELSIF part.role <> r.role OR part.status IN ('left', 'declined') THEN
    DELETE FROM public.live_participants WHERE live_id = r.live_id AND user_id = me;
    INSERT INTO public.live_participants (live_id, user_id, role, status, comments_muted)
    VALUES (r.live_id, me, r.role, 'joined', part.comments_muted);
  ELSIF part.status <> 'joined' THEN
    UPDATE public.live_participants SET status = 'joined', joined_at = now()
    WHERE live_id = r.live_id AND user_id = me;
  END IF;

  UPDATE public.live_invitations SET status = 'accepted', responded_at = now()
  WHERE id = p_id RETURNING * INTO r;
  RETURN r;
END $$;
REVOKE ALL ON FUNCTION public.start_live(text,text,uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.start_live(text,text,uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.invite_to_live(uuid,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.invite_to_live(uuid,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.respond_live_invitation(uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.respond_live_invitation(uuid,boolean) TO authenticated;
COMMIT;
