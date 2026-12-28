# NovaMeet — état de préparation Build 53

**Branche locale :** `build/53-correction`  
**Branche Build 52 actuellement en revue :** non modifiée; toutes les actions distantes prévues ciblent uniquement `build/53-correction`.  
**Projet Supabase ciblé :** `konpsvqdyqrbmcfefabu` uniquement.  
**État de déploiement :** aucun changement de production, aucune migration exécutée, aucun upload TestFlight/App Store à la préparation de cette version locale.

## Runner macOS / GitHub Actions

- Le workflow existant `.github/workflows/ios-build.yml` utilise le runner GitHub hébergé `macos-26-intel`, Xcode 26, tests simulateur, archive Release, export IPA et validation App Store Connect. Le runner a bien démarré; les secrets de signature étaient présents.
- Le push direct de la définition de workflow est refusé par GitHub avec ce jeton (« workflow scope » manquant). Le commit source `9d8aca5` est donc poussé exclusivement sur `build/53-correction`, puis le `workflow_dispatch` existant est appelé sur cette branche avec `submit_testflight=true`.
- Premier run réel `52183726848` : échec du préflight (36 PASS / 1 ECHEC) avant résolution Swift et compilation. Le garde appelait `ci/verify-backend.py`, mêlant validation de référence et sondes réseau; la sortie était masquée. Correction intégrée : assertion locale stricte de l’URL cible, sans requête réseau.
- Sur le run `52183993946`, la compilation simulateur de l’app et de la Share Extension a réussi (`** BUILD SUCCEEDED **`). Le premier essai de tests a dépassé le boot de 240 s; le pré-démarrage en préflight a corrigé ce blocage (38 PASS / 0 ECHEC).
- À la tentative suivante, le simulateur a démarré et XCTest a lancé la suite; l’installation de la Share Extension a d’abord échoué car `CFBundleDisplayName` manquait. Correction locale ajoutée dans `NovaMeetShareExtension/Info.plist` : nom d’affichage et nom du bundle « NovaMeet ».
- Sur le dernier run (`52197403117`), compilation **BUILD SUCCEEDED** et installation de l’extension réussie. La suite a exécuté 70 tests; un test d’intégration réseau a échoué sur deux assertions parce que l’endpoint health a répondu HTTP 402 avec `exceed_cached_egress_quota` (« project is restricted »). Cette observation provient d’une lecture GET, aucun changement serveur n’a été fait. Archive/IPA/upload non atteints.
- Correction locale : le test de disponibilité Supabase est désormais opt-in via `NOVAMEET_RUN_LIVE_BACKEND_TESTS=1`; les tests simulateur ne seront plus dépendants d’un service de production/quota externe. Le prochain run doit passer les autres tests puis continuer à la signature/archive/TestFlight.
- L’envoi demandé est limité à TestFlight (pas de soumission App Store). Secrets Apple requis : `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_API_KEY_P8`, `APPLE_TEAM_ID`; ils ne sont jamais ajoutés au dépôt.

## Modifications préparées dans le code

### Publication photo — diagnostic de l’autorisation

- Ajout d’un marqueur d’étape lors de la publication (`upload`, insertion Story/Post, insertion carrousel).
- En cas d’échec, le journal local indique l’étape et des codes d’erreur limités/filtrés; il n’écrit ni légende, ni chemin de fichier, ni URL signée, ni identifiant membre. L’interface existante conserve son message traduit.
- Cela doit permettre de départager Storage, `posts`, `stories` et `post_media` lors des essais. **Cela ne corrige pas une policy de production inconnue** : la cause RLS doit être établie sur le bon projet avant un ajustement serveur.

### Vidéo — upload fichier et plafond préparé

- L’upload vidéo ne charge plus le fichier entier dans un `Data`; il utilise un transfert depuis fichier avec le JWT de la session et l’en-tête d’identité managée.
- La politique côté app passe de 100 MiB à **250 MiB**; au-delà, un message indique clairement le dépassement et confirme que la qualité du fichier n’est pas réduite. La réponse HTTP Storage `413` et les refus `401/403` ont aussi des messages explicites.
- Migration préparée uniquement : `backend/migrations-proposed/65_private_video_size_limit.sql`, avec préflight strict (bucket privé, valeur de départ 100 MiB, allowlist vidéo) et rollback de configuration associé. **Le seuil serveur réel n’a pas été modifié.** Le plan/projet doit permettre 250 MiB et la migration doit être approuvée avant toute application; sans cela, les vidéos au-dessus de l’ancienne limite échoueront encore côté serveur.
- Le transfert actuel est fichier-vers-HTTP, mais **n’est pas encore un upload TUS reprenable** après coupure réseau; ce test/choix reste ouvert.

### Historique des parties

- Ajout d’un message compréhensible lorsque PostgREST répond précisément `PGRST205` pour `game_history`; les autres erreurs restent distinguées.
- La migration d’archive `61_game_history.sql` et son test SQL existaient déjà dans les propositions du dépôt. Aucun changement ni DDL de production n’a été fait. La réparation réelle dépend de la comparaison entre catalogue, cache PostgREST et historique de migrations du projet cible.
- Préflight de catalogue read-only préparé : `diagnostics/build53_backend_readonly.sql`. Il ne lit pas les lignes utilisateur et se termine par `ROLLBACK`; il n’a pas été exécuté.

### Partage iOS entrant

- Ajout d’une cible Share Extension pour médias image/vidéo, du stockage temporaire App Group, et du code d’import vers le composeur existant Story/publication.
- **Limite iOS importante :** une Share Extension ne dispose pas d’une API prise en charge pour forcer l’ouverture de l’app hôte. Le flux livré ici garde donc le média en attente, affiche « Ouvrez NovaMeet… », puis l’app le récupère à sa prochaine ouverture/activation et ouvre le composeur. Il ne faut pas promettre l’ouverture automatique depuis la feuille de partage.
- L’identifiant App Group doit être enregistré/activé dans le compte Apple Developer et inclus dans les profils de signature de l’app et de l’extension. Les sources et le projet sont prêts pour cette intégration, mais elle n’a pas été validée par signature Xcode.
- Compatibilité effective Snapchat/Instagram et import depuis leurs éléments partagés non testés; les apps source peuvent choisir de ne pas exposer le média.

### Badge LIVE sur bulles Story

- Les bulles d’autres comptes avec un LIVE actif reçu du serveur affichent maintenant un badge rouge « LIVE ».
- Toucher la bulle d’un diffuseur LIVE ouvre la route de sa salle; sinon le comportement Story reste identique.
- L’état est rafraîchi toutes les 15 secondes à partir des diffusions serveur; le code garde l’état précédent en cas d’erreur réseau et l’écran LIVE doit revalider le statut au moment de l’entrée. Un test multi-comptes reste requis.
- Le bouton LIVE existant en bas de la navigation a été conservé.

## Tests ajoutés / vérifications réellement exécutées

- Tests XCTest ajoutés pour les limites taille vidéo et réponses Storage, la confidentialité du diagnostic de publication, le message `PGRST205`, et le rattachement du badge LIVE à l’hôte/diffusion active.
- Vérifications statiques exécutées : `git diff --check` réussi; fichiers plist/entitlements parsés; `.pbxproj` chargé avec succès par le parseur Python `pbxproj`; vérification statique du périmètre de la migration 65.
- Suite Python CI locale exécutée : `python3 -m unittest discover -s ci -p 'test_*.py'` — 4 tests réussis; `ci/local-pg/test_build51_sources.py` et `ci/local-pg/test_ios_referral_wiring.py` — assertions de contrats réussies; `python3 ci/schema-audit.py --quick` — 0 objet absent détecté; `git diff --check` réussi.
- Test isolé supplémentaire : `ci/local-pg/test_build53_video_limit.sh` a réussi sur PostgreSQL 17 local. Il vérifie l’application de la migration 65 sur une fixture jetable, le maintien d’un objet Storage préexistant, le rollback du seul plafond et le refus fail-closed lorsque la configuration initiale n’est pas le seuil audité de 100 MiB. **Ce n’est pas une validation du schéma ni du plan Storage du projet réel.** Le test Build 52 56–62 sur fixture PostgreSQL 17 était également réussi (voir session de travail).
- Compilation Xcode simulateur réellement exécutée sur macOS GitHub pour l’app et la Share Extension : **BUILD SUCCEEDED**. Les XCTest n’ont pas démarré, car le simulateur n’avait pas fini sa migration au délai fixé; la correction de pré-démarrage est en cours.
- **Encore non exécutés :** XCTest, UI tests, archive Release, export IPA, signature/distribution de l’extension, import depuis de vraies apps, upload Storage et essais multi-comptes LIVE. Le sandbox Linux ne fournit pas UIKit/iOS; PostgreSQL 17 local reste limité aux fixtures et n’accorde aucun accès supplémentaire au serveur ciblé.

## Blocages avant l’étiquette « prêt à compiler/tester »

1. Xcode/macOS nécessaire pour parser/assembler réellement les cibles, compiler et exécuter les XCTest; l’App Group et les profils Apple doivent être configurés.
2. Accès en lecture nécessaire au projet exact `konpsvqdyqrbmcfefabu` pour lever les doutes RLS/Storage/cache/migrations. Le connecteur actuel ne liste qu’un autre projet inactif, non utilisé.
3. Validation du plafond plan/global Storage avant la migration 65. Aucun déploiement sans validation explicite.
4. Appareil iOS nécessaire pour Share Extension et tests multi-comptes LIVE.

En conséquence, **le code et les tests sont en préparation sur une branche Build 53 séparée; le Build 53 n’est pas encore prêt à être déclaré opérationnel.**

## Mise à jour après le run 52203149604

- Résultats réels : préflight 38 PASS / 0 ECHEC; compilation simulateur réussie; XCTest 70/70 réussis. L’archive Release a échoué pendant la signature; export IPA et TestFlight non exécutés. Il n’y a donc ni IPA ni confirmation de traitement Apple.
- Cause précise : le profil de distribution réutilisé ne contenait pas l’entitlement App Groups/le groupe `group.app.rork.vfshalqd7dzrrfyc7qzi1`; `NovaMeetShare` n’avait pas de Development Team.
- L’utilisateur avait signalé que le groupe était déjà associé aux App IDs hôte et extension. Le run `52209719004` a révélé que l’App ID extension `app.rork.vfshalqd7dzrrfyc7qzi1.share` n’existait pas dans le compte Apple; l’association à cet identifiant ne peut donc pas être présente. Le projet définit bien cet identifiant dans Debug et Release.
- Run `52209719004` : préflight 38/38, compilation simulateur réussie, XCTest 70/70 réussis; échec pendant la préparation de signature avant l’archive parce que l’App ID de l’extension était absent. Aucun IPA ni envoi TestFlight.
- Correctif poussé au commit `29d4f2e` : identifiant exact extrait du projet, validation des deux teams/profils, profil extension dans ExportOptions, iPhone-only sur les deux configurations Share. Contrat local testé; sept tests Python passent.
- Run `52218057526` : **38 PASS préflight, BUILD SUCCEEDED, TEST SUCCEEDED (70/70)**. Préparation de signature arrêtée avant archive. Le log confirme le vrai Bundle ID `app.rork.vfshalqd7dzrrfyc7qzi1.share` absent au départ; le workflow a enregistré cet identifiant exact (pas un identifiant généré au hasard) et activé `APP_GROUPS` sur cet App ID. Le profil de l’app hôte a ensuite été créé et contient le groupe `group.app.rork.vfshalqd7dzrrfyc7qzi1`.
- Blocage restant établi par preuve : le profil Share créé ne contient pas ce groupe; le script l’a rejeté avant archive. L’activation `APP_GROUPS` ne lie pas le groupe concret. La doc publique ASC n’expose pas d’opération de liaison; l’association doit être faite dans Apple Developer Portal ou via une session portail autorisée, puis revalidée en générant le profil. Le connecteur/API de CI disponible n’a pas cette session.
- Aucun archive Release, IPA, upload/traitement TestFlight n’a eu lieu. Build 53 reste configuré (`CFBundleVersion=53`), mais il n’apparaît pas comme build TestFlight vérifié. Aucune soumission App Store.
- Modifications postérieures au run poussées sur `build/53-correction` (`f7f5f66`, `5348147`) : message neutre pour les erreurs de quota, XCTest correspondant, vérification stricte du Team/App Group signés dans l’IPA et audit DR `NOVAMEET-INFRA-AUDIT.md`. Vérifications locales : 8 tests Python, `py_compile`, `bash -n`, `git diff --check`. Ces changements ne sont pas encore compilés par macOS/XCTest; le run `52218057526` ne les incluait pas.

## Mise à jour après confirmation d’association App Group par la propriétaire

- La propriétaire indique que `group.app.rork.vfshalqd7dzrrfyc7qzi1` est maintenant associé à l’App ID Share `app.rork.vfshalqd7dzrrfyc7qzi1.share`. Cette action portail n’est pas directement observable depuis cette session.
- Correctif local `ceffae6`, poussé sur `build/53-correction` : nouveau contrôle de profil provisioning vérifiant l’App ID exact, `TeamIdentifier` et entitlement team `RDJBD672X4`, App Group attendu, profil distribution (pas de profil dev/ad hoc); rejet si le secret Apple Team du runner ne correspond pas à `RDJBD672X4`. Le contrôle s’applique aux profils hôte et Share avant l’archive. Aucun contournement de vérification.
- Résultat local : `python3 -m unittest discover -s ci -p 'test_*.py' -v` — **14 tests réussis**; `py_compile`, `bash -n` et `git diff --check` réussis.
- La génération d’un nouveau profil, sa preuve de conformité et une exécution GitHub Actions n’ont pas été possibles dans cette session : le connecteur GitHub n’est pas disponible et le CLI `gh` est absent. Aucun profil n’a donc été annoncé conforme; archive, IPA et TestFlight restent non confirmés. Prochaine étape : lancer `iOS — compilation, tests, archive et TestFlight` manuellement sur la branche `build/53-correction`, avec `submit_testflight=true`; le contrôle renforcé doit alors générer puis vérifier les deux profils avant de permettre l’archive. Si le profil Share échoue encore, le job s’arrêtera avant l’archive et son journal exposera précisément l’écart.

## Mise à jour — corrections demandées avant validation iPhone

- Dans `HomeView`, ajout d’une bulle circulaire LIVE toujours présente dans la rangée Stories, avec le texte visible `LIVE` dans la bulle, compteur des diffusions actives, libellé VoiceOver et navigation `Route.live`. Elle réutilise les diffusions déjà rafraîchies par l’écran Home; le bandeau séparé et son polling redondant ont été retirés. Les badges `LIVE` sur les Stories des hôtes en direct sont conservés.
- Le code source comporte les chemins de publication photo/vidéo (`ComposerView`, `MediaService`), affichage de posts vidéo (`PostCard`/`InlineVideo`), publication Story privée (`StoryPublisher`) et lecture Story photo/vidéo (`StoryViewer`). Le résolveur reconstruit les chemins Storage depuis les anciennes URLs signées expirées (`MediaRef.legacy`) sans rendre les buckets privés publics. Cela constitue un audit de code, pas un test sur des médias de production.
- Le Hub LIVE expose start, liste des directs, réponse aux invitations et navigation vers la salle; la salle appelle `LiveEngine` pour rejoindre, caméra/micro/WebRTC, invitations, commentaires et arrêt. Ces flux restent **non testés sur appareils/comptes réels**.
- Tests locaux post-correction : suite Python **17/17**, `py_compile`, `bash -n`, `git diff --check` réussis. Aucun `swiftc` n’est installé dans cet environnement; les XCTest modifiés ne sont donc pas exécutés ici. Aucun iPhone physique n’est connecté/contrôlable depuis les outils de cette session.
- Les essais réels Auth/email, photos/vidéos, Stories, messages/notifications, jeux, profils, LIVE, permissions caméra/micro, RLS/Storage, reconnexion et anciens médias restent à faire sur iPhone et backend autorisé. Le projet Supabase principal/secours ne figure pas dans la liste accessible (seul un autre projet inactif est visible); aucune requête de données, migration ou modification de production n’a été faite.
- Aucun nouveau workflow, profil, archive, IPA ou upload TestFlight n’a été déclenché/confirmé. Il est interdit de qualifier Build 53 de complet ou stable jusqu’aux validations appareil et signing/TestFlight réels.
