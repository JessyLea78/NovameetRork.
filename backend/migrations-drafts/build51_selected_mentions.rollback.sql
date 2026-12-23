-- HISTORICAL BUILD 51 DRAFT — SUPERSEDED; DO NOT APPLY.
-- It assumed posts.photo_tags was jsonb. The verified target contract is text[].
-- Canonical corrected proposal and paired rollback: backend/migrations-proposed/56_selected_mentions.sql
-- and backend/migrations-proposed/56_selected_mentions.rollback.sql.
-- The historical body below is retained for audit/history only.

-- ROLLBACK for unnumbered build51_selected_mentions.sql.
-- Restores the exact legacy caption-parsing behavior from migrations-audit/28_social_v4.sql.
-- This is intentionally unsafe relative to the fix; only use if reverting the app/schema.
BEGIN;

DO $safe_drop$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.posts
     WHERE tagged_profile_ids <> '{}'::uuid[]
  ) THEN
    RAISE EXCEPTION 'posts contain photo-position tags or selected-profile IDs; export/retain them before rollback';
  END IF;
END;
$safe_drop$;
DROP TRIGGER IF EXISTS posts_photo_tags_guard ON public.posts;
DROP FUNCTION IF EXISTS public.guard_post_photo_tags();
DROP TRIGGER IF EXISTS posts_mentions_trg ON public.posts;

CREATE OR REPLACE FUNCTION public.posts_mentions_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE uname text; target uuid; inserted boolean;
BEGIN
  IF NEW.caption IS NULL OR NEW.caption = '' THEN RETURN NEW; END IF;
  FOR uname IN
    SELECT DISTINCT lower(m[1])
    FROM regexp_matches(NEW.caption, '@([A-Za-z0-9_.]{2,30})', 'g') AS m
  LOOP
    SELECT id INTO target FROM public.profiles WHERE lower(username) = uname;
    IF target IS NULL OR target = NEW.user_id THEN CONTINUE; END IF;
    IF public.is_blocked_between(NEW.user_id, target) THEN CONTINUE; END IF;
    inserted := false;
    INSERT INTO public.mentions(post_id, mentioned_user_id, mentioned_by, username)
    VALUES (NEW.id, target, NEW.user_id, uname)
    ON CONFLICT (post_id, mentioned_user_id) DO NOTHING
    RETURNING true INTO inserted;
    IF COALESCE(inserted, false)
       AND NOT public.is_blocked_between(NEW.user_id, target)
       AND coalesce((SELECT notify_mentions FROM public.private_profiles WHERE id = target), true) THEN
      INSERT INTO public.notifications(user_id, actor_id, kind, post_id, body)
      VALUES (target, NEW.user_id, 'mention', NEW.id, '@' || uname);
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.posts_mentions_trg() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER posts_mentions_trg
  AFTER INSERT OR UPDATE OF caption ON public.posts
  FOR EACH ROW EXECUTE FUNCTION public.posts_mentions_trg();

REVOKE INSERT (tagged_profile_ids) ON public.posts FROM authenticated;
REVOKE UPDATE (tagged_profile_ids) ON public.posts FROM authenticated;
ALTER TABLE public.posts DROP COLUMN IF EXISTS tagged_profile_ids;

COMMIT;
