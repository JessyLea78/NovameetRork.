-- 2026-12-15 — Nova LIVE extras : invitations co-hôtes acceptées/refusées,
-- réactions de Noël, notifications aux abonnés au lancement (additif uniquement).
-- ROLLBACK (commenté, à exécuter manuellement si besoin) :
--   DROP TRIGGER IF EXISTS live_notify_start_trg ON public.lives;
--   DROP FUNCTION IF EXISTS public.live_notify_start();
--   DROP TRIGGER IF EXISTS live_notify_cohost_trg ON public.live_participants;
--   DROP FUNCTION IF EXISTS public.live_notify_cohost();
--   ALTER TABLE public.private_profiles DROP COLUMN IF EXISTS notify_live;
--   -- restaurer les CHECK d'origine (statuts sans 'declined', 5 émojis, kinds sans 'live_cohost')
--   -- restaurer live_participants_guard() et join_live() de 22_live.sql, puis :
--   --   DROP FUNCTION IF EXISTS public.join_live(uuid); (ré-exécuter la version 22)

-- Préférence de notification « LIVE » (même famille que notify_likes/follows/...).
ALTER TABLE public.private_profiles
  ADD COLUMN IF NOT EXISTS notify_live boolean NOT NULL DEFAULT true;

-- Statut « declined » pour un co-hôte invité qui refuse.
ALTER TABLE public.live_participants
  DROP CONSTRAINT IF EXISTS live_participants_status_check;
ALTER TABLE public.live_participants
  ADD CONSTRAINT live_participants_status_check
  CHECK (status IN ('invited','joined','left','removed','declined'));

-- Réactions de Noël (en plus des 5 de base).
ALTER TABLE public.live_reactions
  DROP CONSTRAINT IF EXISTS live_reactions_emoji_check;
ALTER TABLE public.live_reactions
  ADD CONSTRAINT live_reactions_emoji_check
  CHECK (emoji IN ('❤️','🔥','👏','😂','😮','🎄','🎅','🎁','❄️','⛄'));

-- Nouveau kind de notification pour l'invitation co-hôte.
ALTER TABLE public.notifications
  DROP CONSTRAINT IF EXISTS notifications_kind_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_kind_check
  CHECK (kind IN ('follow','like','comment','mention','message','story','live','invite','call','world','match','founder_welcome','live_cohost'));

-- Garde participants corrigée : en 22, un co-hôte invité ne pouvait NI accepter
-- (invited -> joined) NI refuser (invited -> declined) — seul joined -> left passait.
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
  -- Soi-même : accepter/refuser une invitation, ou quitter. Jamais toucher comments_muted d'autrui.
  IF auth.uid() = OLD.user_id AND NEW.comments_muted = OLD.comments_muted AND (
       (OLD.status = 'invited' AND NEW.status IN ('joined','declined','left'))
       OR (OLD.status = 'joined' AND NEW.status = 'left')
       OR (OLD.status = 'declined' AND NEW.status = 'left')
     ) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
END $$;

-- join_live : identique à 22, sauf qu'un co-hôte qui a refusé ne peut pas revenir par la porte.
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
    IF p.status = 'declined' THEN RAISE EXCEPTION 'cohost_declined' USING ERRCODE = '42501'; END IF;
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

-- Notification aux abonnés au lancement (respecte notify_live et les blocages).
CREATE OR REPLACE FUNCTION public.live_notify_start()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  INSERT INTO public.notifications (user_id, actor_id, kind, body)
  SELECT f.follower_id, NEW.host_id, 'live', 'est en LIVE : ' || left(NEW.title, 80)
  FROM public.follows f
  JOIN public.private_profiles p ON p.id = f.follower_id
  WHERE f.following_id = NEW.host_id
    AND f.follower_id <> NEW.host_id
    AND coalesce(p.notify_live, true)
    AND NOT public.is_blocked_between(NEW.host_id, f.follower_id);
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS live_notify_start_trg ON public.lives;
CREATE TRIGGER live_notify_start_trg AFTER INSERT ON public.lives
  FOR EACH ROW EXECUTE FUNCTION public.live_notify_start();

-- Notification au co-hôte invité (Accepter / Refuser dans le hub LIVE).
CREATE OR REPLACE FUNCTION public.live_notify_cohost()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE h uuid; t text;
BEGIN
  IF NEW.role <> 'cohost' OR NEW.status <> 'invited' THEN RETURN NEW; END IF;
  SELECT host_id, title INTO h, t FROM public.lives WHERE id = NEW.live_id;
  IF h IS NULL OR h = NEW.user_id THEN RETURN NEW; END IF;
  IF public.is_blocked_between(h, NEW.user_id) THEN RETURN NEW; END IF;
  INSERT INTO public.notifications (user_id, actor_id, kind, body)
  SELECT NEW.user_id, h, 'live_cohost', 'vous invite comme co-animateur : ' || left(coalesce(t,''), 70)
  FROM public.private_profiles p WHERE p.id = NEW.user_id AND coalesce(p.notify_live, true);
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS live_notify_cohost_trg ON public.live_participants;
CREATE TRIGGER live_notify_cohost_trg AFTER INSERT ON public.live_participants
  FOR EACH ROW EXECUTE FUNCTION public.live_notify_cohost();
