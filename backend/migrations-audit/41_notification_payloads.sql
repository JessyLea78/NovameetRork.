-- 41 — Notifications : identifiants de destination manquants.
-- Les invitations de jeu (match/room) et les notifications LIVE ne stockaient
-- aucun identifiant vers leur contenu : le tap retombait sur un hub générique
-- (Jeux / LIVE) ou le profil de l'acteur. On ajoute les colonnes de lien et on
-- met à jour les producteurs concernés. Purement additif : aucune donnée supprimée,
-- les anciennes lignes gardent des ids NULL (l'app les résout en re-cherchant
-- l'invitation / le live en cours, sinon écran « contenu indisponible »).

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS match_id uuid REFERENCES public.game_matches(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS room_id  uuid REFERENCES public.game_rooms(id)  ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS live_id  uuid REFERENCES public.lives(id)       ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS notifications_match_idx ON public.notifications (match_id) WHERE match_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS notifications_room_idx  ON public.notifications (room_id)  WHERE room_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS notifications_live_idx  ON public.notifications (live_id)  WHERE live_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- Invitation à un match 1v1 : la notification porte désormais le match_id.
-- (Seule ligne modifiée par rapport à la version en base : l'INSERT ci-dessous.)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_game_invite(guest uuid, game_kind text)
RETURNS public.game_matches
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE me uuid := auth.uid(); r public.game_matches;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not authenticated'; END IF;
  IF guest IS NULL OR guest = me THEN RAISE EXCEPTION 'invalid player'; END IF;
  IF game_kind NOT IN ('tictactoe', 'connect4', 'rps') THEN RAISE EXCEPTION 'invalid game'; END IF;
  IF NOT can_invite_to_game(me, guest) THEN
    RAISE EXCEPTION 'invite not allowed: this person must follow you or have written to you first';
  END IF;
  PERFORM expire_game_invites(me);

  SELECT * INTO r FROM game_matches
  WHERE host_id = me AND guest_id = guest AND game = game_kind AND status = 'invited';
  IF r.id IS NOT NULL THEN RETURN r; END IF;

  IF (SELECT count(*) FROM game_matches WHERE host_id = me AND created_at > now() - interval '10 minutes') >= 10 THEN
    RAISE EXCEPTION 'too many invites, try again later';
  END IF;

  INSERT INTO game_matches (game, host_id, guest_id) VALUES (game_kind, me, guest) RETURNING * INTO r;
  INSERT INTO notifications (user_id, actor_id, kind, match_id, body)
  VALUES (guest, me, 'invite', r.id, 'vous invite à une partie de ' || game_label(game_kind));
  RETURN r;
END;
$$;

-- ---------------------------------------------------------------------------
-- LIVE : démarrage et invitation co-animateur portent désormais le live_id.
-- (Mêmes corps que la migration 29, seule la colonne live_id est ajoutée.)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.live_notify_start()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  INSERT INTO public.notifications (user_id, actor_id, kind, live_id, body)
  SELECT f.follower_id, NEW.host_id, 'live', NEW.id, 'est en LIVE : ' || left(NEW.title, 80)
  FROM public.follows f
  JOIN public.private_profiles p ON p.id = f.follower_id
  WHERE f.following_id = NEW.host_id
    AND f.follower_id <> NEW.host_id
    AND coalesce(p.notify_live, true)
    AND NOT public.is_blocked_between(NEW.host_id, f.follower_id);
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.live_notify_cohost()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE h uuid; t text;
BEGIN
  IF NEW.role <> 'cohost' OR NEW.status <> 'invited' THEN RETURN NEW; END IF;
  SELECT host_id, title INTO h, t FROM public.lives WHERE id = NEW.live_id;
  IF h IS NULL OR h = NEW.user_id THEN RETURN NEW; END IF;
  IF public.is_blocked_between(h, NEW.user_id) THEN RETURN NEW; END IF;
  INSERT INTO public.notifications (user_id, actor_id, kind, live_id, body)
  SELECT NEW.user_id, h, 'live_cohost', NEW.live_id, 'vous invite comme co-animateur : ' || left(coalesce(t,''), 70)
  FROM public.private_profiles p WHERE p.id = NEW.user_id AND coalesce(p.notify_live, true);
  RETURN NEW;
END $$;
