-- 39 — Notifications manquantes : invitation collaborative (chemin d'insertion directe
-- de l'app dans post_collaborators, qui ne passe pas par le RPC invite_collaborator)
-- et publication dans une chaîne (channel_posts n'avait aucun trigger).
-- Suit exactement le schéma des triggers existants (notify_social, on_message_insert,
-- live_notify_start) : mêmes colonnes, respect de private_profiles via notify_*, contrôle
-- is_blocked_between, aucun envoi à l'auteur lui-même.

-- ---------------------------------------------------------------------------
-- Préférence chaîne (miroir de notify_live / notify_mentions) + colonne de lien.
-- ---------------------------------------------------------------------------
ALTER TABLE public.private_profiles
  ADD COLUMN IF NOT EXISTS notify_channels boolean NOT NULL DEFAULT true;

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS channel_id uuid;

ALTER TABLE public.notifications
  DROP CONSTRAINT IF EXISTS notifications_kind_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_kind_check CHECK (kind = ANY (ARRAY[
    'follow','like','comment','mention','message','story','live','invite','call',
    'world','match','founder_welcome','live_cohost','collab_invite','collab_response',
    'channel_post']));

-- ---------------------------------------------------------------------------
-- 1) Collaboration : post_collaborators en attente → 'collab_invite' à l'invité.
--    Body 'collaboration_invite' : le même jeton que celui déjà émis par le RPC
--    (l'app le traduit). Anti-doublon : sur UPDATE, seule une transition vers
--    'pending' notifie (pending -> pending ne renvoie rien).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.notify_collab_invite()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'pending' THEN RETURN NEW; END IF;
  ELSE
    IF NEW.status <> 'pending' OR OLD.status = 'pending' THEN RETURN NEW; END IF;
  END IF;
  IF NEW.user_id = NEW.invited_by THEN RETURN NEW; END IF;
  IF public.is_blocked_between(NEW.invited_by, NEW.user_id) THEN RETURN NEW; END IF;
  INSERT INTO public.notifications (user_id, actor_id, kind, post_id, body)
  VALUES (NEW.user_id, NEW.invited_by, 'collab_invite', NEW.post_id, 'collaboration_invite');
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS post_collaborators_notify_trg ON public.post_collaborators;
CREATE TRIGGER post_collaborators_notify_trg
  AFTER INSERT OR UPDATE OF status ON public.post_collaborators
  FOR EACH ROW EXECUTE FUNCTION public.notify_collab_invite();

-- Le RPC invite_collaborator ne doit plus insérer sa propre notification :
-- le trigger ci-dessus couvre son INSERT comme son UPDATE (conflit -> pending).
CREATE OR REPLACE FUNCTION public.invite_collaborator(p_post uuid, p_user uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE author uuid;
BEGIN
  SELECT user_id INTO author FROM public.posts WHERE id = p_post;
  IF author IS NULL OR author <> public.acting_uid() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF p_user = author OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user) THEN RAISE EXCEPTION 'invalid_user' USING ERRCODE = '22023'; END IF;
  IF public.is_blocked_between(author, p_user) THEN RAISE EXCEPTION 'blocked' USING ERRCODE = '42501'; END IF;
  INSERT INTO public.post_collaborators (post_id, user_id, invited_by, status)
  VALUES (p_post, p_user, author, 'pending')
  ON CONFLICT (post_id, user_id) DO UPDATE SET status = 'pending', updated_at = now();
  -- Notification 'collab_invite' émise par post_collaborators_notify_trg.
END;
$$;

-- ---------------------------------------------------------------------------
-- 2) Chaînes : nouvelle publication → 'channel_post' aux autres membres
--    (préférence notify_channels, blocages exclus, jamais à l'auteur).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.channel_post_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.notifications (user_id, actor_id, kind, channel_id, body)
  SELECT m.user_id, NEW.author_id, 'channel_post', NEW.channel_id, left(NEW.body, 120)
  FROM public.channel_members m
  JOIN public.private_profiles p ON p.id = m.user_id
  WHERE m.channel_id = NEW.channel_id
    AND m.user_id <> NEW.author_id
    AND coalesce(p.notify_channels, true)
    AND NOT public.is_blocked_between(NEW.author_id, m.user_id);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS channel_posts_notify_trg ON public.channel_posts;
CREATE TRIGGER channel_posts_notify_trg
  AFTER INSERT ON public.channel_posts
  FOR EACH ROW EXECUTE FUNCTION public.channel_post_notify();
