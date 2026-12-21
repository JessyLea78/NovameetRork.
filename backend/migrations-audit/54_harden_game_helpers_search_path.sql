-- 54 — Fixer le search_path des helpers de jeu IMMUTABLE signalés par l'audit Supabase.
-- Appliqué sur le projet Supabase de production le 2026-12-22.
-- Ces quatre fonctions n'accèdent qu'à des fonctions/types intégrés PostgreSQL :
-- pg_catalog suffit et évite toute résolution via un schéma contrôlable par l'appelant.

ALTER FUNCTION public.game_label(text) SET search_path TO pg_catalog;
ALTER FUNCTION public.game_board(jsonb) SET search_path TO pg_catalog;
ALTER FUNCTION public.c4_run(integer[], integer, integer, integer, integer, integer) SET search_path TO pg_catalog;
ALTER FUNCTION public.try_uuid(text) SET search_path TO pg_catalog;

-- Vérification :
-- SELECT proname, proconfig FROM pg_proc
-- WHERE pronamespace = 'public'::regnamespace
--   AND proname IN ('game_label','game_board','c4_run','try_uuid');
