-- Build 52 / 64 — Invitations LIVE en cours de diffusion (spectateur ou co-animateur).
-- Adds invited viewers/co-hosts based on the earlier migration-44 design, after proposals 63 capacity.
-- Additif uniquement : nouvelle table + RPC SECURITY DEFINER, nouveau kind de
-- notification 'live_invite'. Aucune table existante modifiée dans son schéma
-- (seule la contrainte CHECK de notifications.kind est étendue, comme en 29/39).
-- L'existant reste inchangé : start_live/join_live (les spectateurs peuvent
-- toujours rejoindre spontanément), invitations co-hôte au lancement
-- (live_participants 'invited' + notification 'live_cohost', migration 41).
-- ROLLBACK (commenté, à exécuter manuellement si besoin) :
--   DROP TABLE IF EXISTS public.live_invitations;
--   DROP FUNCTION IF EXISTS public.invite_to_live(uuid, uuid, text);
--   DROP FUNCTION IF EXISTS public.cancel_live_invitation(uuid);
--   DROP FUNCTION IF EXISTS public.respond_live_invitation(uuid, boolean);
--   (restaurer notifications_kind_check sans 'live_invite' — voir migration 39)

CREATE TABLE IF NOT EXISTS public.live_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  live_id uuid NOT NULL REFERENCES public.lives(id) ON DELETE CASCADE,
  inviter_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  invitee_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role text NOT NULL DEFAULT 'viewer' CHECK (role IN ('viewer', 'cohost')),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'accepted', 'declined', 'expired', 'cancelled')),
  created_at timestamptz NOT NULL DEFAULT now(),
  responded_at timestamptz,
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '2 hours'),
  CHECK (inviter_id <> invitee_id)
);
-- Une seule invitation en attente par (live, invité) : le doublon est impossible en base.
CREATE UNIQUE INDEX IF NOT EXISTS live_invitations_one_pending
  ON public.live_invitations (live_id, invitee_id) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS live_invitations_invitee_idx
  ON public.live_invitations (invitee_id, created_at DESC) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS live_invitations_live_idx
  ON public.live_invitations (live_id, created_at DESC);

ALTER TABLE public.live_invitations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.live_invitations FROM anon, authenticated;
GRANT SELECT ON public.live_invitations TO authenticated;
-- Aucun INSERT/UPDATE/DELETE direct : écriture uniquement via les RPC ci-dessous.

-- Lecture : l'invité, l'inviteur, et l'hôte du LIVE (pour suivre les envois des co-animateurs).
DROP POLICY IF EXISTS live_invitations_select ON public.live_invitations;
CREATE POLICY live_invitations_select ON public.live_invitations FOR SELECT TO authenticated
  USING (
    invitee_id = auth.uid()
    OR inviter_id = auth.uid()
    OR EXISTS (SELECT 1 FROM public.lives l WHERE l.id = live_id AND l.host_id = auth.uid())
  );

-- Le kind 'live_invite' doit passer la contrainte existante (étendue, liste live de 39).
ALTER TABLE public.notifications
  DROP CONSTRAINT IF EXISTS notifications_kind_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_kind_check CHECK (kind = ANY (ARRAY[
    'call','channel_post','collab_invite','collab_response','comment','follow',
    'founder_accepted','founder_invitation','founder_refused','founder_welcome',
    'invite','like','live','live_cohost','live_invite','match','mention','message',
    'story','story_comment','world']));

-- ---------------------------------------------------------------------------
-- Helpers internes (même règle 18+ que start_live, migration 37 : date NULL refusée).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.live_invitee_is_adult(p_user uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT NOT coalesce(
    (SELECT birth_date FROM public.private_profiles WHERE id = p_user)
      > (current_date - interval '18 years'), true);
$$;
REVOKE ALL ON FUNCTION public.live_invitee_is_adult(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.live_invitee_is_adult(uuid) TO authenticated;

-- Nombre de co-animateurs déjà comptés pour le plafond de 6 (hors p_exclude) :
-- participants cohost invités/présents + invitations cohost en attente non expirées.
CREATE OR REPLACE FUNCTION public.live_cohost_count(p_live uuid, p_exclude uuid)
RETURNS int LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT
    (SELECT count(*)::int FROM public.live_participants
      WHERE live_id = p_live AND role = 'cohost' AND status IN ('invited', 'joined')
        AND user_id <> p_exclude)
    +
    (SELECT count(*)::int FROM public.live_invitations
      WHERE live_id = p_live AND role = 'cohost' AND status = 'pending'
        AND expires_at > now() AND invitee_id <> p_exclude
        AND NOT EXISTS (SELECT 1 FROM public.live_participants cp
          WHERE cp.live_id = live_invitations.live_id AND cp.user_id = live_invitations.invitee_id
            AND cp.role = 'cohost' AND cp.status IN ('invited', 'joined')));
$$;
REVOKE ALL ON FUNCTION public.live_cohost_count(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.live_cohost_count(uuid, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- invite_to_live : hôte ou co-animateur déjà présent only.
-- ---------------------------------------------------------------------------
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
REVOKE ALL ON FUNCTION public.invite_to_live(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.invite_to_live(uuid, uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- cancel_live_invitation : l'inviteur (ou l'hôte) annule une invitation en attente.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cancel_live_invitation(p_id uuid)
RETURNS public.live_invitations
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  me uuid := auth.uid();
  r public.live_invitations;
  h uuid;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  SELECT * INTO r FROM public.live_invitations WHERE id = p_id FOR UPDATE;
  IF r.id IS NULL THEN RAISE EXCEPTION 'invitation_not_found' USING ERRCODE = '42501'; END IF;
  SELECT host_id INTO h FROM public.lives WHERE id = r.live_id;
  IF r.inviter_id <> me AND h <> me THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF r.status = 'cancelled' THEN RETURN r; END IF;
  IF r.status <> 'pending' THEN RAISE EXCEPTION 'invitation_not_pending'; END IF;
  IF r.expires_at <= now() THEN
    UPDATE public.live_invitations SET status = 'expired', responded_at = now()
    WHERE id = p_id RETURNING * INTO r;
    RAISE EXCEPTION 'invitation_expired';
  END IF;
  UPDATE public.live_invitations SET status = 'cancelled', responded_at = now()
  WHERE id = p_id RETURNING * INTO r;
  RETURN r;
END $$;
REVOKE ALL ON FUNCTION public.cancel_live_invitation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_live_invitation(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- respond_live_invitation : l'invité accepte (participant créé/activé, sans doublon)
-- ou refuse. Accepter revérifie LIVE en cours, 18+, blocages, bannissement et plafonds.
-- ---------------------------------------------------------------------------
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
REVOKE ALL ON FUNCTION public.respond_live_invitation(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.respond_live_invitation(uuid, boolean) TO authenticated;

-- Realtime : même publication que les autres tables LIVE (rafraîchissement du hub/feuille).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
                 WHERE pubname = 'supabase_realtime' AND tablename = 'live_invitations') THEN
    BEGIN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.live_invitations;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
END $$;
