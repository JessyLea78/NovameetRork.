-- 55 — Recipient-bound founder invitation delivery and response lifecycle.
-- Additive only: does not rewrite/cancel/delete historical invitations, accounts,
-- founder roles, numbers, notifications, or referral rows. Migration 53 and 54 are untouched.
-- Apply only after explicit production authorization and schema review.
BEGIN;

-- Make the target and recipient lifecycle explicit. Old invitations remain unchanged.
ALTER TABLE public.founder_invitations
  ADD COLUMN IF NOT EXISTS invited_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS viewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS refused_at timestamptz,
  ADD COLUMN IF NOT EXISTS refusal_reason text;
CREATE INDEX IF NOT EXISTS founder_invitations_invited_user_id_idx
  ON public.founder_invitations(invited_user_id);

-- Correlates an in-app notification and APNs delivery with one exact invitation.
ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS founder_invitation_id uuid
    REFERENCES public.founder_invitations(id) ON DELETE CASCADE;
CREATE INDEX IF NOT EXISTS notifications_founder_invitation_idx
  ON public.notifications(user_id, founder_invitation_id, kind)
  WHERE founder_invitation_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS notifications_founder_invitation_once_idx
  ON public.notifications(user_id, founder_invitation_id, kind)
  WHERE founder_invitation_id IS NOT NULL
    AND kind IN ('founder_invitation','founder_accepted','founder_refused');

-- Preserve the exact allowed notification values already installed, then add the
-- three lifecycle kinds. Never silently narrow an existing app's notification types.
DO $constraint$
DECLARE
  existing_values text[];
  allowed_values text[];
BEGIN
  SELECT ARRAY(
    SELECT DISTINCT match[1]
    FROM pg_constraint c
    CROSS JOIN LATERAL regexp_matches(pg_get_constraintdef(c.oid), '''([^'']+)''', 'g') AS match
    WHERE c.conrelid = 'public.notifications'::regclass
      AND c.conname = 'notifications_kind_check'
    ORDER BY match[1]
  ) INTO existing_values;
  IF existing_values IS NULL OR cardinality(existing_values) = 0 THEN
    RAISE EXCEPTION '55 requires the existing notifications_kind_check; inspect schema before applying';
  END IF;
  SELECT ARRAY(SELECT DISTINCT value FROM unnest(existing_values || ARRAY[
    'founder_invitation','founder_accepted','founder_refused'
  ]) AS valueset(value) ORDER BY value) INTO allowed_values;
  ALTER TABLE public.notifications DROP CONSTRAINT notifications_kind_check;
  EXECUTE format('ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check CHECK (kind = ANY (%L::text[]))', allowed_values);
END
$constraint$;

-- Search all existing user accounts by pseudo, display/full name, or exact/partial UUID.
-- Keep the established RPC result contract consumed by the OWNER interface.
CREATE OR REPLACE FUNCTION public.owner_search_users(p_query text DEFAULT '', p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid, username text, display_name text, avatar_url text, created_at timestamptz,
  is_verified boolean, is_editorial boolean, app_role text, founder_number integer,
  posts_count bigint, reports_count bigint, suspended boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE q text := btrim(coalesce(p_query, ''));
BEGIN
  PERFORM public.assert_owner();
  IF left(q, 1) = '@' THEN q := substr(q, 2); END IF;
  RETURN QUERY
  SELECT p.id, p.username, p.display_name, p.avatar_url, p.created_at, p.is_verified, p.is_editorial,
    r.role, r.founder_number,
    (SELECT count(*) FROM public.posts WHERE user_id = p.id),
    (SELECT count(*) FROM public.reports WHERE target_user_id = p.id),
    EXISTS (SELECT 1 FROM public.user_suspensions s WHERE s.user_id = p.id AND s.lifted_at IS NULL)
  FROM public.profiles p
  LEFT JOIN public.app_roles r ON r.user_id = p.id
  WHERE q = ''
     OR coalesce(p.username, '') ILIKE '%' || q || '%'
     OR coalesce(p.display_name, '') ILIKE '%' || q || '%'
     OR concat_ws(' ', p.first_name, p.last_name) ILIKE '%' || q || '%'
     OR p.id::text ILIKE '%' || q || '%'
  ORDER BY p.created_at DESC
  LIMIT 30 OFFSET greatest(0, coalesce(p_offset, 0));
END;
$$;
REVOKE ALL ON FUNCTION public.owner_search_users(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_search_users(text, integer) TO authenticated;

-- Creates exactly one pending invitation for an existing profile, plus one in-app
-- notification in the same transaction. A per-recipient advisory lock prevents races;
-- the RPC does not require friendship, email input, or a share-token fallback.
CREATE OR REPLACE FUNCTION public.create_founder_invitation_for_user(
  p_user_id uuid,
  p_note text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  me uuid := auth.uid();
  invitation_id uuid;
  raw_token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
BEGIN
  PERFORM public.assert_owner();
  IF p_user_id IS NULL THEN RAISE EXCEPTION 'profile_required' USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = p_user_id AND NOT coalesce(p.is_editorial, false)) THEN
    RAISE EXCEPTION 'profile_not_found' USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM public.app_roles r WHERE r.user_id = p_user_id) THEN
    RAISE EXCEPTION 'already_member' USING ERRCODE = 'P0001';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('founder_invitation:' || p_user_id::text, 0));
  IF EXISTS (
    SELECT 1 FROM public.founder_invitations i
    WHERE i.invited_user_id = p_user_id AND i.used_at IS NULL AND i.revoked_at IS NULL
      AND i.refused_at IS NULL AND i.expires_at > clock_timestamp()
  ) THEN RAISE EXCEPTION 'invitation_deja_active' USING ERRCODE = 'P0001'; END IF;

  INSERT INTO public.founder_invitations(created_by, token_hash, note, invited_user_id, expires_at)
  VALUES (me, sha256(convert_to(raw_token, 'UTF8')),
          left(coalesce(btrim(p_note), ''), 120), p_user_id, clock_timestamp() + interval '30 days')
  RETURNING id INTO invitation_id;

  INSERT INTO public.notifications(user_id, actor_id, kind, body, founder_invitation_id)
  VALUES (p_user_id, me, 'founder_invitation', 'invitation_fondateur', invitation_id);
  RETURN invitation_id;
END;
$$;
REVOKE ALL ON FUNCTION public.create_founder_invitation_for_user(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_founder_invitation_for_user(uuid, text) TO authenticated;

-- Client success contract: verify the recipient notification row exists before the
-- operation can be reported as delivered to the in-app inbox. The legacy UUID RPC
-- remains available for compatibility, while the updated app calls this v2 wrapper.
CREATE OR REPLACE FUNCTION public.create_founder_invitation_for_user_v2(
  p_user_id uuid,
  p_note text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  invitation_id uuid;
  notification_id uuid;
BEGIN
  invitation_id := public.create_founder_invitation_for_user(p_user_id, p_note);
  SELECT n.id INTO notification_id
  FROM public.notifications n
  WHERE n.user_id = p_user_id AND n.kind = 'founder_invitation'
    AND n.founder_invitation_id = invitation_id AND n.read = false
  ORDER BY n.created_at DESC LIMIT 1;
  IF notification_id IS NULL THEN
    RAISE EXCEPTION 'founder_notification_missing' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object(
    'invitation_id', invitation_id,
    'notification_id', notification_id,
    'in_app_notification_created', true
  );
END;
$$;
REVOKE ALL ON FUNCTION public.create_founder_invitation_for_user_v2(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_founder_invitation_for_user_v2(uuid, text) TO authenticated;

-- The recipient can read only invitations bound to auth.uid(); no token hash/raw token
-- is returned. Status is derived from server fields, never from message text or referral data.
CREATE OR REPLACE FUNCTION public.my_founder_invitations_v2()
RETURNS TABLE(id uuid, note text, created_at timestamptz, expires_at timestamptz,
  viewed_at timestamptz, used_at timestamptz, refused_at timestamptz, revoked_at timestamptz,
  sender_id uuid, sender_username text, sender_display_name text, sender_avatar_url text,
  statut text, unread boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  RETURN QUERY
  SELECT i.id, i.note, i.created_at, i.expires_at, i.viewed_at, i.used_at, i.refused_at, i.revoked_at,
    i.created_by, p.username, p.display_name, p.avatar_url,
    CASE WHEN i.revoked_at IS NOT NULL THEN 'annulee'
         WHEN i.refused_at IS NOT NULL THEN 'refusee'
         WHEN i.used_at IS NOT NULL THEN 'acceptee'
         WHEN i.expires_at <= clock_timestamp() THEN 'expiree'
         ELSE 'en_attente' END,
    i.viewed_at IS NULL
  FROM public.founder_invitations i
  LEFT JOIN public.profiles p ON p.id = i.created_by
  WHERE i.invited_user_id = me
  ORDER BY i.created_at DESC
  LIMIT 100;
END;
$$;
REVOKE ALL ON FUNCTION public.my_founder_invitations_v2() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_founder_invitations_v2() TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_founder_invitation_seen_v2(p_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  UPDATE public.founder_invitations SET viewed_at = coalesce(viewed_at, clock_timestamp())
  WHERE id = p_id AND invited_user_id = me;
  IF NOT FOUND THEN RAISE EXCEPTION 'invitation_not_found' USING ERRCODE = 'P0002'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_founder_invitation_seen_v2(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_founder_invitation_seen_v2(uuid) TO authenticated;

-- Atomic acceptance: exact recipient only, lock the invitation and the shared founder
-- number allocator, choose the next free 002..100, then consume the invitation.
CREATE OR REPLACE FUNCTION public.accept_founder_invitation_v2(p_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  me uuid := auth.uid();
  invitation public.founder_invitations%ROWTYPE;
  number_assigned integer;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT * INTO invitation FROM public.founder_invitations WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR invitation.invited_user_id IS DISTINCT FROM me THEN
    RAISE EXCEPTION 'invitation_reservee' USING ERRCODE = '42501';
  END IF;
  IF invitation.used_at IS NOT NULL THEN RAISE EXCEPTION 'invitation_deja_acceptee' USING ERRCODE = 'P0001'; END IF;
  IF invitation.refused_at IS NOT NULL THEN RAISE EXCEPTION 'invitation_refusee' USING ERRCODE = 'P0001'; END IF;
  IF invitation.revoked_at IS NOT NULL THEN RAISE EXCEPTION 'invitation_annulee' USING ERRCODE = 'P0001'; END IF;
  IF invitation.expires_at <= clock_timestamp() THEN RAISE EXCEPTION 'invitation_expiree' USING ERRCODE = 'P0001'; END IF;
  IF EXISTS (SELECT 1 FROM public.app_roles r WHERE r.user_id = me) THEN
    RAISE EXCEPTION 'already_member' USING ERRCODE = 'P0001';
  END IF;

  PERFORM pg_advisory_xact_lock(100100);
  -- Another accepted/direct assignment may have committed while this transaction waited.
  IF EXISTS (SELECT 1 FROM public.app_roles r WHERE r.user_id = me) THEN
    RAISE EXCEPTION 'already_member' USING ERRCODE = 'P0001';
  END IF;
  SELECT candidate INTO number_assigned
  FROM generate_series(2, 100) AS valueset(candidate)
  WHERE NOT EXISTS (SELECT 1 FROM public.app_roles r WHERE r.founder_number = valueset.candidate)
  ORDER BY candidate LIMIT 1;
  IF number_assigned IS NULL THEN RAISE EXCEPTION 'founders_full' USING ERRCODE = 'P0001'; END IF;

  INSERT INTO public.app_roles(user_id, role, founder_number)
  VALUES (me, 'founder', number_assigned);
  UPDATE public.founder_invitations SET used_by = me, used_at = clock_timestamp() WHERE id = p_id;
  INSERT INTO public.notifications(user_id, actor_id, kind, body, founder_invitation_id)
  VALUES (invitation.created_by, me, 'founder_accepted', 'invitation_fondateur_acceptee', p_id);
  RETURN jsonb_build_object('ok', true, 'reason', 'accepted', 'role', 'founder', 'founder_number', number_assigned);
END;
$$;
REVOKE ALL ON FUNCTION public.accept_founder_invitation_v2(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_founder_invitation_v2(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.refuse_founder_invitation_v2(p_id uuid, p_reason text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  me uuid := auth.uid();
  invitation public.founder_invitations%ROWTYPE;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT * INTO invitation FROM public.founder_invitations WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR invitation.invited_user_id IS DISTINCT FROM me THEN
    RAISE EXCEPTION 'invitation_reservee' USING ERRCODE = '42501';
  END IF;
  IF invitation.used_at IS NOT NULL THEN RAISE EXCEPTION 'invitation_deja_acceptee' USING ERRCODE = 'P0001'; END IF;
  IF invitation.refused_at IS NOT NULL THEN RAISE EXCEPTION 'invitation_deja_refusee' USING ERRCODE = 'P0001'; END IF;
  IF invitation.revoked_at IS NOT NULL THEN RAISE EXCEPTION 'invitation_annulee' USING ERRCODE = 'P0001'; END IF;
  IF invitation.expires_at <= clock_timestamp() THEN RAISE EXCEPTION 'invitation_expiree' USING ERRCODE = 'P0001'; END IF;

  UPDATE public.founder_invitations
  SET refused_at = clock_timestamp(), refusal_reason = left(nullif(btrim(p_reason), ''), 300)
  WHERE id = p_id;
  INSERT INTO public.notifications(user_id, actor_id, kind, body, founder_invitation_id)
  VALUES (invitation.created_by, me, 'founder_refused', 'invitation_fondateur_refusee', p_id);
END;
$$;
REVOKE ALL ON FUNCTION public.refuse_founder_invitation_v2(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.refuse_founder_invitation_v2(uuid, text) TO authenticated;

-- A separate OWNER list version avoids changing the established RPC's return contract.
CREATE OR REPLACE FUNCTION public.owner_founder_invitations_v2()
RETURNS TABLE(id uuid, note text, created_at timestamptz, expires_at timestamptz,
  used_by uuid, used_at timestamptz, revoked_at timestamptz,
  invited_user_id uuid, invited_username text, refused_at timestamptz, statut text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  PERFORM public.assert_owner();
  RETURN QUERY
  SELECT i.id, i.note, i.created_at, i.expires_at, i.used_by, i.used_at, i.revoked_at,
    i.invited_user_id, p.username, i.refused_at,
    CASE WHEN i.revoked_at IS NOT NULL THEN 'annulee'
         WHEN i.refused_at IS NOT NULL THEN 'refusee'
         WHEN i.used_at IS NOT NULL THEN 'acceptee'
         WHEN i.expires_at <= clock_timestamp() THEN 'expiree'
         ELSE 'en_attente' END
  FROM public.founder_invitations i LEFT JOIN public.profiles p ON p.id = i.invited_user_id
  ORDER BY i.created_at DESC LIMIT 100;
END;
$$;
REVOKE ALL ON FUNCTION public.owner_founder_invitations_v2() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_founder_invitations_v2() TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
