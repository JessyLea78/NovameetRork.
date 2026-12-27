# Build 52 — lecture seule du schéma Primary

Date de vérification locale : 2026-11-28. Cible exclusivement déclarée : `konpsvqdyqrbmcfefabu` (URL issue de `ci/config.json`). Les requêtes utilisent le point d'accès REST public en lecture seule, avec `limit=0` pour les probes de colonnes; aucune ligne n'a été lue ou modifiée.

| Objet | Résultat REST | Interprétation limitée |
|---|---|---|
| `public.posts.photo_tags` | HTTP 401, `42501` | Colonne reconnue par PostgREST; lecture anon interdite (présente) |
| `public.posts.tagged_profile_ids` | HTTP 400, `42703` | Colonne absente du cache de schéma exposé |
| `public.stories.photo_display_seconds` | HTTP 400, `42703` | Colonne absente du cache de schéma exposé |
| `public.story_replies.story_owner_id` | HTTP 400, `42703` | Colonne absente du cache de schéma exposé |
| `public.messages.story_id` | HTTP 400, `42703` | Colonne absente du cache de schéma exposé |
| `public.game_history` | HTTP 404, `PGRST205` | Table absente du cache de schéma exposé |

Ces sondes confirment uniquement l'existence/absence des noms indiqués dans le cache PostgREST au moment du test. Elles ne donnent pas les définitions complètes des contraintes, fonctions, triggers, ACL, politiques RLS, objets Storage, ni l'historique `schema_migrations`. Le connecteur de gestion Supabase ne liste que `xhievcvwjbioevrgfnqk` (INACTIVE) et ne donne pas accès au Primary; ce projet inactif n'a pas été interrogé. Les migrations 56–62 restent donc des propositions locales validées sous PostgreSQL 17 isolé, **non appliquées et non autorisées pour production**.

## Recommandation avant tout déploiement

Obtenir un accès de lecture administrateur au seul Primary, comparer son historique et les définitions complètes aux préconditions des migrations proposées, vérifier les grants/RLS et déclencheurs exacts, puis présenter le diff SQL final pour approbation explicite. Aucun DDL de production n'a été exécuté.
