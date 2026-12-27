# NovaMeet — audit initial de la prochaine mise à jour

**Date :** 28 novembre 2026  
**Dépôt examiné :** `NovameetRork`, branche `build/52-correction`, HEAD `256f4f07dc01c931ca748535deeb124950113154` (`ci: compiler report for d426a1f [skip ci]`).  
**Cible Supabase demandée :** `konpsvqdyqrbmcfefabu` — aucune autre cible utilisée.  
**Nature du travail :** lecture et préparation seulement. Aucun fichier applicatif modifié; aucune donnée, migration ou configuration de production modifiée.

## Conclusion exécutive

Le dépôt désormais fourni contient les sources Swift iOS, le projet Xcode, des migrations/audits numérotés jusqu’à 55, des propositions 56–64, et une migration proposée pour `game_history`. Cela permet d’isoler plusieurs limites certaines côté client. En revanche, **la cause exacte de l’erreur photo et l’état réel du schéma Supabase restent non prouvés**, car le compte/connecteur ne donne pas accès au projet cible : `list_projects` ne montre que `xhievcvwjbioevrgfnqk` en état INACTIVE. Ce projet n’a pas été utilisé.

Aucune des demandes n’est considérée corrigée ou testée en conditions réelles. L’audit ci-dessous sépare les constats vérifiables du dépôt des points qui nécessitent la base cible ou un appareil iOS.

## Constats vérifiables dans le code

### 1. Photos — « Action non autorisée »

- `ios-novameet/NovaMeet/Core/Supa.swift` transforme une erreur contenant `row-level security` ou SQLSTATE `42501` en message générique **« Action non autorisée. »**. Cette chaîne n’indique pas quelle table, ligne, policy ou opération a été refusée.
- `Create/ComposerView.swift` téléverse le média privé, puis insère la publication, puis ses lignes de carrousel. L’échec peut donc survenir à plusieurs étapes distinctes; l’interface actuelle ne permet pas de les départager.
- `Core/Media.swift` place les médias de publication dans `private-media` avec un chemin préfixé par l’identité active. Dans le dépôt, `backend/migrations-audit/03_private_media.sql` prévoit une policy d’upload limitée au dossier du propriétaire et `posts insert own` limite l’auteur au compte actif; des politiques restrictives supplémentaires existent dans les autres migrations.
- `backend/migrations-audit/17_managed_identities.sql` réécrit plusieurs policies `auth.uid()` en `public.acting_uid()`. Le code iOS prend aussi en charge les identités éditoriales managées. Ce flux est un cas de test important, mais **rien ne prouve que ce soit la cause signalée**.

**Cause racine : indéterminée.** Sans l’erreur Supabase brute (HTTP, code PostgreSQL/PostgREST, étape) et sans les policies/grants réellement installés dans le projet cible, il serait hasardeux de changer RLS ou les autorisations. La correction préparée doit d’abord instrumenter/consigner sans contenu privé l’étape et le code d’erreur, puis tester l’upload Storage séparément de l’insert `posts` et de `post_media` avec compte ordinaire et identité managée.

### 2. Vidéos — plafond actuellement certain dans le dépôt

- `Core/Media.swift` refuse explicitement toute vidéo de plus de **100 × 1024 × 1024 octets (100 MiB)** côté app.
- `backend/migrations-audit/03_private_media.sql` crée `private-media` avec `file_size_limit = 104857600` (100 MiB), dans le dépôt.
- L’envoi de publication passe par `Data(contentsOf:)`, donc lit le fichier entier en mémoire et utilise ensuite l’upload standard; l’envoi ne reprend pas un transfert partiel après interruption.
- Les vidéos Story sont aussi préparées par `DMMediaPrep.prepareVideo`; la vidéo d’une Story reste limitée à 60 secondes. Il ne faut pas confondre cette limite de durée avec la limite de taille d’un post.

Cela établit une double limite **dans le code et dans la migration du dépôt**, pas la configuration effective aujourd’hui sur Supabase. Pour autoriser des fichiers plus grands sans perte de qualité, il faudra synchroniser une limite serveur appropriée avec une stratégie d’upload adaptée (idéalement reprise/résumable ou transfert depuis fichier), garder l’original intact et afficher une erreur claire lorsque le plafond réel est dépassé. Une simple hausse du garde-fou iOS ne suffirait pas.

### 3. Historique des jeux

- Le code `Games/OnlineGames.swift` appelle `record_solo_game_history` et interroge `game_history`, filtré sur l’identité du joueur.
- `backend/types.ts` déclare la table et la RPC, mais les types générés ne prouvent pas que la table existe dans la base en production.
- L’historique existe dans `backend/migrations-proposed/61_game_history.sql` et son rollback associé; elle **n’est pas** dans les migrations d’audit 01–55. La proposition ajoute les archives solo, match et room, les règles RLS joueur-participant, et un backfill des parties terminées existant au moment de l’application. Le test de régression associé est `backend/tests/build51_game_history.sql`.
- Le README des propositions décrit la chaîne des propositions 56–62. Ces propositions sont des fichiers de travail versionnés, non une preuve d’application en production. Le dossier `migrations-audit` s’arrête à 55.

Une ancienne sonde PostgREST signalait `404/PGRST205` pour `game_history`, ce qui indique une absence du cache REST à ce moment-là, sans prouver l’absence de la table PostgreSQL ni l’état courant du projet. Il faut comparer le catalogue, le cache PostgREST et l’historique Supabase avant de choisir entre réparation de cache, migration déjà appliquée mais non exposée, ou application d’une migration. **Ne pas lancer 61 à l’aveugle** : elle échoue volontairement si des objets existent déjà et ses backfills doivent être examinés face aux données actuelles.

### 4. Partage entrant iOS depuis Snapchat/Instagram/autres apps

- Le projet Xcode ne déclare qu’une cible d’application principale et des cibles de tests; aucun Share Extension / target d’extension et aucune configuration `NSExtension` ne sont présents.
- L’app implémente le partage sortant avec `ShareLink`/`UIActivityViewController` à certains endroits. `RootView.onOpenURL` traite les liens NovaMeet/auth; il n’importe pas d’image ou vidéo partagée en entrée.

**Constat :** le flux demandé (choisir un média dans une autre app, ouvrir NovaMeet avec ce média préchargé) n’est pas implémenté dans ce dépôt. La piste technique est une Share Extension iOS recevant les types d’éléments compatibles, écrivant de manière sûre un brouillon transférable, puis une remise vers l’app principale et le composeur Story/publication. Les capacités dépendent de ce que l’application source expose à la feuille de partage; il ne faut pas promettre un import universel depuis toutes les apps. À vérifier sur appareils réels, particulièrement vidéos volumineuses, extension annulée, application froide et utilisateur déconnecté.

### 5. LIVE sur les bulles Story

- `HomeView.storiesRow` affiche les groupes Story et ouvre le lecteur Story. Il n’y a actuellement aucun marquage LIVE lié aux auteurs de ces bulles ni navigation directe à un LIVE depuis ces bulles.
- Le dépôt dispose déjà de `API.runningLives()` et d’un `LiveNowStrip` qui actualise la liste environ toutes les 45 secondes; le hub LIVE et `Route.liveRoom` existent.
- Le bouton/onglet LIVE de navigation existant est distinct et doit rester. Aucun changement n’a été fait à la navigation.

La future implémentation pourra réutiliser la source serveur des diffusions live réelles, associer l’ID d’hôte aux groupes Story, afficher un anneau/point rouge accessible et diriger le tap vers la route de la salle correspondante. La liste doit être rafraîchie ou invalidée à la fin du live afin que l’indicateur disparaisse automatiquement; le serveur reste l’autorité de statut. Vérifier aussi absence de faux positifs, mises à jour inter-comptes et live terminé entre l’affichage et le tap.

## Préparation des corrections et des tests

1. **Débloquer la base exacte :** accorder le rôle/connecteur en lecture au projet `konpsvqdyqrbmcfefabu`, ou fournir un export récent et contrôlé du schéma/catalogue, des politiques, grants, fonctions/triggers Storage et de l’historique de migrations. Ne pas remplacer par le seul projet visible.
2. **Erreur photo :** journalisation structurée de l’étape de publication et du code/nom de contrainte sans URL signée, jeton, légende ni données personnelles; essais photo simple, Story et carrousel avec compte normal et identité managée; vérifier que l’objet Storage n’est référencé qu’après insert réussi et qu’un échec ne supprime aucune publication existante.
3. **Vidéo :** décider une limite contractuelle précise en octets après vérification du plan, bucket et mode d’upload réels; tester juste sous/au-dessus de la limite, 20/100/250 MiB et interruption réseau; valider intégrité, lecture et qualité visuelle identiques à l’original. Conserver un message de dépassement explicite.
4. **Historique :** vérifier les tables/colonnes et les migrations appliquées; revue parité `61_game_history.sql` contre schéma réel; exécuter ses tests RLS solo, match et room dans une base PostgreSQL isolée; valider résultats/adversaires/détails et confidentialité avant toute proposition d’application.
5. **Share Extension :** tests appareil réel à partir de Photos, Snapchat et Instagram si l’élément est offert par la source; photo/vidéo, app froide/ouverte, annulation, taille limite, retour composeur et permissions.
6. **LIVE + non-régression :** comptes A/B/C; démarrage, présence sur la bulle, tap/rejoindre, fin/hôte absent, rafraîchissement auto et absence de live; confirmer visuellement que le bouton LIVE inférieur reste en place. Rejouer les parcours de publication, Story, DM, jeux, appels, navigation et login.

## Exécution des tests et limites de cette session

- Aucun test de l’app iOS en simulateur/appareil n’a été exécuté. L’environnement courant ne fournit pas `xcodebuild`.
- Le harnais local SQL du dépôt est `ci/local-pg/test_build52_migrations.sh`; il dépend des binaires PostgreSQL 17. Ceux-ci ne sont pas disponibles dans cet environnement, donc je ne marque pas cette suite comme exécutée.
- Aucun appel SQL de production, migration, écriture ou modification de bucket n’a été effectué.
- Aucune correction n’a été apportée au code. La branche source est restée propre lors de l’inspection.

## Blocage immédiat

Pour achever l’audit backend sans risque, il manque l’accès de lecture au **bon** projet Supabase et, pour les tests iOS, un runner macOS/Xcode ou des appareils de recette. Jusqu’à cela, les pistes de correction ci-dessus sont des préparations, pas des conclusions sur l’état de production. Toute migration restera soumise à approbation explicite avant application.
