# Build 52 — état de l'audit primaire (lecture seule)

## Faits fournis par la propriétaire, non recalculés ici

La propriétaire indique que le projet `konpsvqdyqrbmcfefabu` contient 1 559 publications, 360 avec `media_url`, 33 avec `media_path`, `post_media` vide, 101 objets Storage (36 `media`, 65 `private-media`) et une migration déclarée jusqu'à 55. Ces nombres ne sont pas présentés comme une mesure indépendante de cet environnement.

## Vérifications sans écriture effectuées ici

- `python3 ci/schema-audit.py --quick` a interrogé uniquement les colonnes/l'endpoint avec `limit=0`; les sept contrôles historiques y sont visibles et aucun de ces objets testés n'est absent.
- Des sondes PostgREST ciblées avec la clé publishable, `GET` et `limit=0` ont observé :

| Objet sondé | Résultat HTTP | Interprétation limitée |
|---|---:|---|
| `posts.tagged_profile_ids` | 400 / `42703` | Colonne absente du cache PostgREST |
| `posts.photo_tags` | 401 / `42501` | Colonne reconnue, requête anonyme interdite |
| `story_replies`, `story_replies.story_owner_id`, `story_reply_drafts`, `messages.story_id` | 401 / `42501` | Objets/colonnes reconnus avant le refus de privilège |
| `comments.media_path`, `media_bucket`, `media_duration` | 401 / `42501` | Colonnes reconnues avant le refus de privilège |
| `story_comments`, `notifications.story_id`, `notifications.story_comment_id` | 401 / `42501` | Objets/colonnes reconnus avant le refus de privilège |
| `stories.photo_display_seconds` | 400 / `42703` | Colonne absente du cache PostgREST |
| `game_history` | 404 / `PGRST205` | Table absente du cache PostgREST |
| `live_invitations` | 401 / `42501` | Table reconnue avant le refus de privilège |

Ces sondes ne lisent aucune ligne utilisateur et ne vérifient ni le catalogue PostgreSQL, ni les définitions exactes, les triggers, index, grants, RLS ou l'état de la migration ledger. Les réponses « reconnu » peuvent également dépendre du cache PostgREST.

- La tentative de catalogue SQL read-only via le connecteur Supabase sur `konpsvqdyqrbmcfefabu` a été refusée **403** par l'application. `list_projects` continue de ne montrer que le projet `xhievcvwjbioevrgfnqk`; aucune action n'a été faite sur celui-ci.

## Conséquence pour les migrations

Les sondes ne concordent pas avec l'hypothèse qu'aucun objet des propositions 57–59 n'existe : plusieurs de leurs tables/colonnes sont déjà reconnus par PostgREST malgré l'historique déclaré jusqu'à 55. Leurs préflights locaux refuseraient certains doublons. **Ne pas appliquer 56–63 en production sur la base de l'historique seul.** Il faut réconcilier les définitions/catalogues et la migration ledger sur le Primary avant de préparer une migration qui préserve cet état.

## Inventaire médias non destructif

`diagnostics/build52_media_inventory_readonly.sql` est un inventaire SQL en transaction READ ONLY : il compte les références, compare les chemins aux noms d'objets Storage et liste les références non résolues sans télécharger les médias ni modifier/supprimer quoi que ce soit. Il n'a pas pu être exécuté ici contre le catalogue privilégié; aucun fichier média n'a été restauré, déplacé ou réimporté.

## Changements locaux en cours

La branche de travail contient maintenant :

- régénération des URLs publiques Storage depuis le chemin extrait, pour éviter qu'une ancienne URL signée expirée ne masque un média;
- pagination incrémentale des publications de profil et des publications collaboratives au-delà de l'ancien plafond de 60, sans contourner les règles RLS ou `show_on_profile` des autres comptes;
- invitations LIVE en cours et avant démarrage, notification push/in-app et réponse volontaire dans le hub;
- proposition additive `63_live_seven_broadcasters.sql` (hôte + six co-animateurs vidéo; les spectateurs restent séparés) avec rollback conservateur.

Ces modifications locales ne sont pas encore validées par le run Xcode suivant. Les tests PostgreSQL des propositions 56–62 utilisent un fixture local, pas le Primary. Aucun changement de données ou schéma hébergé n'a été appliqué.
