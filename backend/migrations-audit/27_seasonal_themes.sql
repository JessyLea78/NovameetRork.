-- 2026-12-15 — NovaMeet: seasonal themes (reusable, OWNER-editable event windows).
-- Additive and reversible. Rollback block at the end.
BEGIN;

CREATE TABLE IF NOT EXISTS public.seasonal_themes (
  key text PRIMARY KEY CHECK (key ~ '^[a-z0-9_]{2,60}$'),
  title text NOT NULL,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  enabled boolean NOT NULL DEFAULT false,
  config jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at)
);
ALTER TABLE public.seasonal_themes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.seasonal_themes FROM anon, authenticated;
GRANT SELECT ON public.seasonal_themes TO anon, authenticated;

DROP POLICY IF EXISTS "seasonal themes public read" ON public.seasonal_themes;
CREATE POLICY "seasonal themes public read" ON public.seasonal_themes
  FOR SELECT TO anon, authenticated USING (enabled = true);
DROP POLICY IF EXISTS "seasonal themes owner read" ON public.seasonal_themes;
CREATE POLICY "seasonal themes owner read" ON public.seasonal_themes
  FOR SELECT TO authenticated USING (public.is_owner());

CREATE OR REPLACE FUNCTION public.set_seasonal_theme(
  p_key text, p_starts timestamptz, p_ends timestamptz, p_enabled boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  IF p_key IS NULL OR p_key !~ '^[a-z0-9_]{2,60}$' THEN RAISE EXCEPTION 'invalid_seasonal_key'; END IF;
  IF p_starts IS NULL OR p_ends IS NULL OR p_ends <= p_starts THEN RAISE EXCEPTION 'invalid_seasonal_window'; END IF;
  INSERT INTO seasonal_themes(key, title, starts_at, ends_at, enabled, updated_at)
  VALUES (p_key, p_key, p_starts, p_ends, p_enabled, now())
  ON CONFLICT (key) DO UPDATE SET starts_at = EXCLUDED.starts_at, ends_at = EXCLUDED.ends_at,
    enabled = EXCLUDED.enabled, updated_at = now();
END $$;

REVOKE ALL ON FUNCTION public.set_seasonal_theme(text, timestamptz, timestamptz, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_seasonal_theme(text, timestamptz, timestamptz, boolean) TO authenticated;

INSERT INTO public.seasonal_themes(key, title, starts_at, ends_at, enabled, config) VALUES
 ('christmas_2026', 'Noël 2026',
  '2026-12-01 00:00:00 Europe/Paris'::timestamptz, '2026-12-26 23:59:59 Europe/Paris'::timestamptz, true,
  '{"kind":"christmas","snow":true,"decorations":true,"greeting":"Joyeux Noël"}'::jsonb),
 ('newyear_2027', 'Nouvel An 2027',
  '2026-12-27 00:00:00 Europe/Paris'::timestamptz, '2027-01-03 23:59:59 Europe/Paris'::timestamptz, true,
  '{"kind":"newyear","snow":false,"decorations":true,"greeting":"Bonne année"}'::jsonb),
 ('halloween', 'Halloween',
  '2027-10-31 00:00:00 Europe/Paris'::timestamptz, '2027-10-31 23:59:59 Europe/Paris'::timestamptz, false,
  '{"kind":"halloween","snow":false,"decorations":true}'::jsonb),
 ('valentines', 'Saint-Valentin',
  '2027-02-14 00:00:00 Europe/Paris'::timestamptz, '2027-02-14 23:59:59 Europe/Paris'::timestamptz, false,
  '{"kind":"valentines","snow":false,"decorations":true}'::jsonb),
 ('novameet_anniversary', 'Anniversaire NovaMeet',
  '2027-06-15 00:00:00 Europe/Paris'::timestamptz, '2027-06-19 23:59:59 Europe/Paris'::timestamptz, false,
  '{"kind":"anniversary","snow":false,"decorations":true}'::jsonb)
ON CONFLICT (key) DO NOTHING;

COMMIT;

-- ROLLBACK (manual):
-- DROP FUNCTION IF EXISTS public.set_seasonal_theme(text, timestamptz, timestamptz, boolean);
-- DROP TABLE IF EXISTS public.seasonal_themes CASCADE;
