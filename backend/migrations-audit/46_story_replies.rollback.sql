-- Rollback de la migration 46 : retire uniquement l'objet créé par cette migration.
begin;
drop policy if exists "story replies read"   on public.story_replies;
drop policy if exists "story replies insert" on public.story_replies;
drop policy if exists "story replies delete" on public.story_replies;
drop table if exists public.story_replies;
commit;
