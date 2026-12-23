-- PROPOSED VERSIONED MIGRATION 56_selected_mentions: Build 52 compatibility/features.
-- Additive only; not yet applied to any Supabase project.
-- Target baseline is repository migrations through 55; verify against the exact
-- Primary project migration history and schema before any production application.
-- Local PostgreSQL 17 regression suite: ci/local-pg/test_build52_migrations.sh.
-- This is a proposed migration only. Never apply it to a Supabase project without explicit owner authorization.
--
-- Fixes the unsafe caption-scanning mention trigger: a caption token is only actionable
-- when it resolves to a real profile AND that profile UUID was explicitly selected by
-- the client. The UUID, not a username substring, is the source of association.
-- Existing mention rows/notifications are intentionally not deleted or rewritten.

BEGIN;

DO $preflight$
DECLARE
  trigger_definition text;
  function_definition text;
  trigger_function regprocedure;
BEGIN
  IF to_regclass('public.posts') IS NULL OR to_regclass('public.profiles') IS NULL
     OR to_regclass('public.mentions') IS NULL THEN
    RAISE EXCEPTION 'build52 mentions baseline tables are missing';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='posts'
                AND column_name='tagged_profile_ids') THEN
    RAISE EXCEPTION 'build52 mentions: tagged_profile_ids already exists; audit schema before applying';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='posts'
                    AND column_name='photo_tags' AND udt_name='_text'
                    AND is_nullable='NO' AND column_default IS NOT NULL
                    AND position('{}' in column_default) > 0) THEN
    RAISE EXCEPTION 'build52 mentions: expected posts.photo_tags text[] NOT NULL with a default; audit schema';
  END IF;
  IF NOT has_column_privilege('authenticated','public.posts','photo_tags','INSERT')
     OR NOT has_column_privilege('authenticated','public.posts','photo_tags','UPDATE') THEN
    RAISE EXCEPTION 'build52 mentions: existing photo_tags column grants differ from the audited app contract';
  END IF;
  IF to_regprocedure('public.guard_post_photo_tags()') IS NOT NULL
     OR to_regprocedure('public.try_parse_photo_tag_text(text)') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_trigger WHERE NOT tgisinternal AND tgname='posts_photo_tags_guard') THEN
    RAISE EXCEPTION 'build52 photo-tag guard collision; audit before applying';
  END IF;

  -- Verify the trigger/function that will be replaced is the known migration-28 caption
  -- mention trigger. Never silently replace an unknown/custom trigger implementation.
  SELECT t.tgfoid::regprocedure, pg_get_triggerdef(t.oid)
    INTO trigger_function, trigger_definition
    FROM pg_trigger t
   WHERE t.tgrelid='public.posts'::regclass AND t.tgname='posts_mentions_trg'
     AND NOT t.tgisinternal;
  IF trigger_definition IS NULL OR trigger_function IS DISTINCT FROM 'public.posts_mentions_trg()'::regprocedure
     OR lower(trigger_definition) NOT LIKE '%after insert%'
     OR lower(trigger_definition) NOT LIKE '%update of caption%' THEN
    RAISE EXCEPTION 'posts_mentions_trg is missing or differs from the audited caption trigger; inspect before replacement';
  END IF;
  function_definition := lower(pg_get_functiondef('public.posts_mentions_trg()'::regprocedure));
  IF position('regexp_matches' IN function_definition)=0
     OR position('public.mentions' IN function_definition)=0
     OR position('public.notifications' IN function_definition)=0
     OR position('inserted' IN function_definition)=0
     OR position('public.is_blocked_between' IN function_definition)=0 THEN
    RAISE EXCEPTION 'posts_mentions_trg function body is incompatible with the audited baseline; inspect before replacement';
  END IF;
END;
$preflight$;

ALTER TABLE public.posts
  ADD COLUMN tagged_profile_ids uuid[] NOT NULL DEFAULT '{}'::uuid[];
-- photo_tags is an existing production column (confirmed by the owner). Never recreate,
-- rewrite, backfill, or change its default; only add selected profile IDs.
-- Keep existing photo_tags grants untouched; the preflight requires the real iOS insert/update contract.
-- Grant only the additive ID column needed by the current client.
GRANT INSERT (tagged_profile_ids) ON public.posts TO authenticated;
GRANT UPDATE (tagged_profile_ids) ON public.posts TO authenticated;

CREATE FUNCTION public.try_parse_photo_tag_text(p_value text)
RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  RETURN p_value::jsonb;
EXCEPTION WHEN invalid_text_representation THEN
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.try_parse_photo_tag_text(text) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.guard_post_photo_tags()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE raw_tag text; tag jsonb; pid uuid; x numeric; y numeric; positioned_count integer := 0;
BEGIN
  -- photo_tags is the existing text[] contract. Position tags are JSON text entries;
  -- non-JSON/other legacy strings remain opaque and are never rewritten or rejected.
  IF cardinality(COALESCE(NEW.tagged_profile_ids, '{}'::uuid[])) > 100 THEN
    RAISE EXCEPTION 'too_many_selected_profiles' USING ERRCODE = '22023';
  END IF;
  IF cardinality(COALESCE(NEW.tagged_profile_ids, '{}'::uuid[])) <>
       (SELECT count(DISTINCT selected_id)::integer
          FROM unnest(COALESCE(NEW.tagged_profile_ids, '{}'::uuid[])) AS selected(selected_id))
     OR EXISTS (
       SELECT 1 FROM unnest(COALESCE(NEW.tagged_profile_ids, '{}'::uuid[])) AS selected(selected_id)
        WHERE selected_id IS NULL OR selected_id=NEW.user_id
           OR NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=selected_id)
           OR public.is_blocked_between(NEW.user_id,selected_id)
     ) THEN
    RAISE EXCEPTION 'invalid_or_duplicate_selected_profile_id' USING ERRCODE = '22023';
  END IF;

  FOREACH raw_tag IN ARRAY COALESCE(NEW.photo_tags, ARRAY[]::text[]) LOOP
    tag := public.try_parse_photo_tag_text(raw_tag);
    IF tag IS NULL OR jsonb_typeof(tag) <> 'object'
       OR NOT (tag ?| ARRAY['profile_id','x','y']) THEN
      CONTINUE;
    END IF;
    positioned_count := positioned_count + 1;
    IF positioned_count > 20 OR NOT (tag ?& ARRAY['profile_id','x','y']) THEN
      RAISE EXCEPTION 'invalid_photo_tag_shape_or_count' USING ERRCODE = '22023';
    END IF;
    BEGIN
      pid := (tag->>'profile_id')::uuid;
      x := (tag->>'x')::numeric;
      y := (tag->>'y')::numeric;
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'invalid_photo_tag_shape' USING ERRCODE = '22023';
    END;
    IF pid IS NULL OR x IS NULL OR y IS NULL
       OR x NOT BETWEEN 0 AND 1 OR y NOT BETWEEN 0 AND 1
       OR NOT (pid = ANY(COALESCE(NEW.tagged_profile_ids, '{}'::uuid[])))
       OR pid = NEW.user_id
       OR NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = pid)
       OR public.is_blocked_between(NEW.user_id, pid) THEN
      RAISE EXCEPTION 'invalid_or_unselected_photo_tag' USING ERRCODE = '22023';
    END IF;
  END LOOP;
  IF positioned_count > 0 AND NEW.kind <> 'photo' THEN
    RAISE EXCEPTION 'only_classic_photo_posts_can_have_position_tags' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_post_photo_tags() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER posts_photo_tags_guard
  BEFORE INSERT OR UPDATE OF photo_tags, tagged_profile_ids, kind, user_id ON public.posts
  FOR EACH ROW EXECUTE FUNCTION public.guard_post_photo_tags();

CREATE OR REPLACE FUNCTION public.posts_mentions_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  target_ids uuid[];
  target record;
  inserted_count integer;
BEGIN
  -- Require exact @username tokens found in caption AND their exact profile UUID
  -- in tagged_profile_ids. The regex boundaries prevent @alice matching @alice2.
  SELECT COALESCE(array_agg(DISTINCT x.id ORDER BY x.id), '{}'::uuid[])
    INTO target_ids
  FROM (
    SELECT p.id
    FROM regexp_matches(
      COALESCE(NEW.caption, ''),
      '(^|[^A-Za-z0-9_.])@([A-Za-z0-9_.]{2,30})([^A-Za-z0-9_.]|$)',
      'g'
    ) AS m
    JOIN public.profiles p ON lower(p.username) = lower(m[2])
    WHERE p.id = ANY(COALESCE(NEW.tagged_profile_ids, '{}'::uuid[]))
    UNION
    SELECT p.id
    FROM unnest(CASE WHEN NEW.kind = 'photo' THEN COALESCE(NEW.photo_tags, ARRAY[]::text[]) ELSE ARRAY[]::text[] END) AS raw(value)
    CROSS JOIN LATERAL (SELECT public.try_parse_photo_tag_text(raw.value) AS value) AS parsed
    JOIN public.profiles p ON p.id::text = (parsed.value->>'profile_id')
    WHERE jsonb_typeof(parsed.value) = 'object'
      AND parsed.value ?& ARRAY['profile_id','x','y']
      AND p.id = ANY(COALESCE(NEW.tagged_profile_ids, '{}'::uuid[]))
  ) AS x
  WHERE x.id <> NEW.user_id
    AND NOT public.is_blocked_between(NEW.user_id, x.id);

  -- Remove stale tag relations on caption/tag edits. Notification rows remain as
  -- immutable history; removing/re-adding a mention may generate a new event.
  DELETE FROM public.mentions m
   WHERE m.post_id = NEW.id
     AND m.mentioned_by = NEW.user_id
     AND NOT (m.mentioned_user_id = ANY(target_ids));

  FOR target IN
    SELECT p.id, lower(p.username) AS username
    FROM public.profiles p
    WHERE p.id = ANY(target_ids)
    ORDER BY p.id
  LOOP
    INSERT INTO public.mentions(post_id, mentioned_user_id, mentioned_by, username)
    VALUES (NEW.id, target.id, NEW.user_id, target.username)
    ON CONFLICT (post_id, mentioned_user_id) DO NOTHING;
    GET DIAGNOSTICS inserted_count = ROW_COUNT;

    IF inserted_count > 0
       AND coalesce((SELECT pp.notify_mentions
                       FROM public.private_profiles pp
                      WHERE pp.id = target.id), true) THEN
      INSERT INTO public.notifications(user_id, actor_id, kind, post_id, body)
      VALUES (target.id, NEW.user_id, 'mention', NEW.id, '@' || target.username);
    END IF;
  END LOOP;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.posts_mentions_trg() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS posts_mentions_trg ON public.posts;
CREATE TRIGGER posts_mentions_trg
  AFTER INSERT OR UPDATE OF caption, tagged_profile_ids, photo_tags ON public.posts
  FOR EACH ROW EXECUTE FUNCTION public.posts_mentions_trg();

COMMIT;
