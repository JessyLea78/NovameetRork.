-- 2026-12-15 — NovaMeet: suppression définitive des ambiances saisonnières.
-- Aucune donnée supprimée : les thèmes restent en base, simplement désactivés.
-- L'app iOS ne lit plus cette table (rendu permanent normal pour tous).

BEGIN;
UPDATE public.seasonal_themes SET enabled = false, updated_at = now();
COMMIT;
