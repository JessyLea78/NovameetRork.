-- 55 — Retirer l'EXECUTE client inutile des fonctions exclusivement déclenchées par trigger.
-- Appliqué sur le projet Supabase de production le 2026-12-22.
-- PostgreSQL vérifie EXECUTE à la création du trigger ; l'exécution ultérieure du trigger
-- ne dépend pas du droit EXECUTE du rôle qui a déclenché l'événement.
-- acting_uid() reste callable : les politiques RLS l'utilisent comme helper.
-- username_available(text) reste public pour le parcours d'inscription.
-- owner_network_stats(integer) reste callable par authenticated mais plus par anon.

DO $hardening$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT DISTINCT p.oid::regprocedure AS signature
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND (
        p.prorettype = 'trigger'::regtype
        OR p.prorettype = 'event_trigger'::regtype
      )
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.signature);
  END LOOP;

  REVOKE EXECUTE ON FUNCTION public.owner_network_stats(integer) FROM PUBLIC, anon;
END
$hardening$;

-- Vérification : les fonctions de trigger ne sont plus appelables par les clients,
-- mais les triggers restent présents dans pg_trigger / information_schema.triggers.
