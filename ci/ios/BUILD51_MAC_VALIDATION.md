# Build 51 — revue et procédure de validation Mac/Xcode

État au 28 novembre 2026. Cette procédure est préparatoire : aucun build Xcode, XCTest, simulateur ni iPhone n'a été exécuté depuis ce workspace Linux. Elle n'autorise aucun changement Supabase hébergé, commit, push, déploiement ou publication.

## 1. Résultat de la revue du protocole iPhone

Le plan principal couvre déjà les parcours demandés : Stories, réponses Story textuelles/vocales en DM, notification et synchronisation, retrait global/audio privé, commentaires vocaux post et Story, durée photo manuelle/5/10/15 s avec vidéo conservée, sélection/coordonnées/profil des tags, historique solo/1v1/Quiz/rematch/RLS, CallKit/WebRTC et reconnexion, LIVE.

J'ai complété `BUILD51_IPHONE_TEST_PLAN.md` avec les trous qui méritaient une vérification explicite : durabilité/isolement des brouillons, absence de double écriture Story, erreurs de suppression après effacement Storage, ouverture du profil depuis un tag modifié, cas limites d'historique et la frontière local/hébergé. Cela reste un protocole, pas un résultat de test.

Couverture résiduelle à garder visible pendant la recette : APNs dépend d'une configuration existante et de vrais jetons; les états de réseau, audio Bluetooth, verrouillage, thermique et rétablissement CallKit/WebRTC exigent de vrais appareils; le fixture PostgreSQL ne couvre pas Auth, Storage, Realtime, Edge Functions ou APNs.

## 2. Revue des brouillons SQL et des rollbacks

Aucune référence d'application automatique à `backend/migrations-drafts/` n'a été trouvée dans les scripts d'exécution du dépôt. Le seul runner repéré est `ci/local-pg/test_build51_drafts.sh`, qui applique les fichiers à un fixture PostgreSQL local puis fait les rollbacks. Les brouillons restent non numérotés et ne doivent pas être intégrés à un runner de déploiement sans revue et autorisation explicites.

| Brouillon | Préflight observé | Rollback / constat |
|---|---|---|
| `build51_selected_mentions.sql` | Refuse les colonnes cibles et collisions du nouveau guard photo-tag. | Refuse de perdre les tags/IDs conservés. Restaure le trigger de mentions supposé par le baseline. Ne pas l'utiliser si le baseline réel diffère. |
| `build51_story_conversation_replies.sql` | Refuse les colonnes/table de brouillons, collisions de fonctions/triggers et vérifie la résolution des anciens replies. | Refuse si brouillons ou messages portent encore des données Build 51; restaure des politiques legacy supposées. |
| `build51_post_voice_comments.sql` | Vérifie colonnes, fonctions et politiques Storage déjà présentes. | Refuse si des lignes référencent encore des enregistrements; vérifier aussi les objets Storage orphelins avant usage. |
| `build51_story_comments.sql` | Vérifie la table, colonnes de notification, fonctions, trigger et politique Storage. | Garde maintenant le rollback fermé si des commentaires ou destinations de notification existent; il ne supprime plus les notifications. Les données/objets non liés doivent néanmoins être conservés et examinés. |
| `build51_story_photo_duration.sql` | Vérifie la table et la définition attendue de `stories_music_check`; refuse la réapplication du nouveau check. | Refuse le rollback si la signature Build 51 n'est pas présente ou si des photos ont encore `duration_seconds=0`; convertir avant rollback. |
| `build51_game_history.sql` | Refuse une table/fonction/trigger en collision. | Refuse désormais si des archives existent; aucune ligne d'historique n'est supprimée par un rollback exécuté selon la garde. |
| `build51_message_retraction_cleanup.sql` | Vérifie l'existence et la signature fonctionnelle du `retract_message(uuid)` de la migration 43 avant remplacement. | Vérifie que Build 51 est installé avant restauration du baseline 43. |

Les contraintes des deux types de commentaires vocaux exigent maintenant `media_duration IS NOT NULL`, avec un test SQL négatif pour les valeurs NULL. Les régressions locales passent après cette correction.

Le runner local teste maintenant les sept préflights contre une seconde application, teste que le rollback de l'historique refuse une archive non vide, que les rollbacks Story-comment et durée photo refusent les données conservées, puis exécute les sept smoke tests sur le fixture. Le replay final local a passé. Il ne prouve ni l'absence de collisions sur le schéma officiel réel, ni les droits/contrats de Supabase hébergé.

## 3. Revue statique modèle/API/schéma et compilation

Alignements visibles :

- `Post.photoTags` / `taggedProfileIds` et `PostInsert` / `PostPhotoTagsUpdate` correspondent aux colonnes et permissions ciblées par `build51_selected_mentions.sql`.
- `Message.storyId`, `MessageInsert.storyId`, le champ `messages.story_id` et `retract_message(p_message uuid)` correspondent au brouillon Story/DM et au RPC de suppression.
- `StoryComment`, `StoryCommentInsert` et l'API lisent/écrivent les colonnes déclarées par `story_comments.sql`; `GameHistoryEntry`, son filtre de participants et `record_solo_game_history(p_source_id uuid, p_game text, p_score integer, p_detail jsonb)` concordent sur les noms/types visibles.
- Les champs de notification Story dans le modèle iOS concordent avec les colonnes ajoutées par la migration Story comments.

Écarts et risques statiques à traiter/valider :

1. Les types `backend/types.ts` incluent maintenant `story_comments`, les deux colonnes Story de `notifications` et leurs relations SQL. `npm exec --yes --package=typescript@5 -- tsc --noEmit --skipLibCheck --strict backend/types.ts` a réussi; ils restent à régénérer depuis le schéma final après toute évolution ultérieure.
2. `API.retractMessage` couvre les messages texte, Story, photo, audio, vidéo/miniature et partage : validation des chemins privés dans le dossier du compte et de la conversation, suppression Storage confirmée avant le RPC, puis une reprise du RPC idempotent. Si les deux appels échouent après Storage, une référence DB peut encore pointer vers un objet supprimé; l'UI reste en erreur et l'élément demeure réessayable. Ce scénario doit encore être vérifié sur Supabase local réel.
3. La suite `NovaMeetTests/ConfigurationServeurTests` inclut `serveurRéellementJoignable`, qui appelle `/auth/v1/health` sur l'URL embarquée dans `NovaMeet/Config.swift` (actuellement le domaine Supabase configuré du produit). Le test est une lecture de santé, pas une migration, mais il contacte un Supabase hébergé. Pour éviter ce contact, l'exclure comme dans la commande ci-dessous. Ne lancez pas `ci/setup-config.py --set` pour un endpoint local : ce script impose le domaine de production configuré et écrit aussi `ci/config.json`.

Pas d'erreur de type Swift certaine identifiée lors de la lecture ciblée, mais cela ne vaut **pas** une compilation. `xcodebuild` et `swift` sont absents de l'environnement courant Linux; aucune vérification de type, linking Supabase/WebRTC, XCTest, installation ou exécution iOS n'a été possible ici.

## 4. Procédure Xcode sur Mac — build et XCTest sans endpoint hébergé

### Prérequis

- Mac avec une version de macOS compatible avec Xcode 16 ou ultérieur, Xcode installé et ouvert une première fois, outils en ligne de commande actifs (`xcode-select -p`). Le projet déclare iOS 18.0 et Swift 5.0.
- Accès réseau pour résoudre les Swift Packages Supabase et WebRTC au premier build; ensuite préférer les versions résolues du workspace, ne pas mettre à jour les dépendances pendant la recette.
- Clone/worktree Build 51 conservé intégralement; aucun reset/clean Git. Vérifier le bon dépôt et noter `git status --short` sans créer de commit.
- Pour les XCTest du simulateur, Xcode et un simulateur iOS 18+ disponible. Pour iPhone, deux appareils physiques iOS 18+, deux comptes de test distincts, câble/autorisation développeur et un profil de développement déjà disponible. Ne pas activer de mise à jour automatique du portail développeur.

### Étapes reproductibles

Depuis la racine du dépôt :

```sh
cd /chemin/vers/NOVAMEET-SOURCE-RECOVERY-2026-11-28
xcodebuild -version
xcode-select -p
xcodebuild -list -project ios-novameet/NovaMeet.xcodeproj
xcrun simctl list devices available
xcodebuild -resolvePackageDependencies \
  -project ios-novameet/NovaMeet.xcodeproj -scheme NovaMeet
```

Build du simulateur sans signature :

```sh
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/NovaMeet-Build51"
xcodebuild build \
  -project ios-novameet/NovaMeet.xcodeproj -scheme NovaMeet \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO
```

Exécuter la suite XCTest du scheme en excluant uniquement la suite qui contacte l'endpoint configuré :

```sh
RESULT="$PWD/build51-simulator-$(date +%Y%m%d-%H%M%S).xcresult"
xcodebuild test \
  -project ios-novameet/NovaMeet.xcodeproj -scheme NovaMeet \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=latest' \
  -derivedDataPath "$DERIVED" -resultBundlePath "$RESULT" \
  -skip-testing:NovaMeetTests/ConfigurationServeurTests \
  CODE_SIGNING_ALLOWED=NO
```

Remplacer `iPhone 16` par un nom renvoyé par `simctl list devices available`. Si Xcode ne reconnaît pas ce filtre de suite Swift Testing, vérifier les identifiants avec `xcodebuild test -showTestPlans`/les logs de découverte, puis filtrer les tests de logique Build 51 et exclure `ConfigurationServeurTests`; ne retirer le filtre qu'en acceptant consciemment un GET vers l'URL hébergée configurée. Garder le `.xcresult` et le log complet avec les versions, sans publier de jetons.

Si les validations doivent couvrir également `ConfigurationServeurTests`, prévoir un endpoint local et des valeurs locales configurés dans une copie temporaire de `Config.swift` — le fichier actuel et `ci/config.json` ne doivent pas être remplacés/perdus. Sauvegarder le fichier exact avant modification, ne jamais utiliser de clé secrète, ne pas lancer le script de config de production, et restaurer le fichier depuis cette sauvegarde après le test. La configuration actuelle du dépôt ne sait pas cibler un Supabase local.

### XCTest sur iPhone

1. Vérifier manuellement dans Xcode le scheme `NovaMeet`, le target `NovaMeetTests`, le bundle id `app.rork.vfshalqd7dzrrfyc7qzi1` et l'équipe/profil de signature déjà installés. Ne pas cocher « Automatically manage signing » si cela nécessite une modification du portail; ne pas passer `-allowProvisioningUpdates`.
2. Connecter un iPhone de test, relever son UDID via `xcrun xctrace list devices`, puis lancer le même `xcodebuild test` avec `-destination 'platform=iOS,id=<UDID>'`, un nouveau `-resultBundlePath`, et `-skip-testing:NovaMeetTests/ConfigurationServeurTests`. La signature locale doit être disponible; ne pas substituer un profil de production.
3. Tester l'application interactive manuellement selon `BUILD51_IPHONE_TEST_PLAN.md`. Le scheme partagé n'inclut qu'un target XCTest dans `TestAction`; aucune UI automation couvrant les scénarios de produit n'est présente dans ce protocole.
4. Pour deux iPhones, répéter avec le même build de test et deux comptes. Les tests APNs ne sont possibles que si l'app ID/profil et le backend APNs de test sont déjà configurés; ne créer ni modifier ces réglages distants sans autorisation.

### Backend nécessaire aux parcours E2E

Le dépôt ne possède pas de `supabase/config.toml` ni de stack locale Auth/Storage/Realtime prête à démarrer. Le fixture SQL Build 51 est isolé et ne peut pas servir seul l'application iOS. Avant les tests interactifs, il faut donc préparer **hors production** une stack Supabase locale complète, contenant le baseline de schéma validé, Auth, Storage, Realtime et les fonctions/ICE nécessaires, puis appliquer/rejouer les brouillons manuellement après correction et revue, seulement sur cette stack. Pour des iPhones, le serveur local doit être accessible sur le LAN du Mac; `localhost` sur le téléphone désigne le téléphone et non le Mac. Ne pas lancer la suite contre le Supabase embarqué par défaut.

Le runner SQL existant peut effacer la base locale `novameet_build51_local` avec `DROP DATABASE ... WITH (FORCE)` et suppose les binaires PostgreSQL de son environnement. Avant son usage sur Mac, vérifier son endpoint/port et sa cible; ne jamais lui fournir une URL ou des credentials hébergés. Il n'est pas un runner Supabase complet.

## 5. Ce qui est impossible ici / blocages à lever

- Compilation Swift/Xcode et exécution XCTest : impossible sur le runner Linux actuel, faute d'outils Apple.
- Simulateurs, signature Apple et essais réels (micro, CallKit, route audio, push APNs, réseau cellulaire/Wi‑Fi, caméra, LIVE, batterie/thermique) : nécessitent Mac/Xcode et appareils physiques.
- Parcours E2E Auth/Storage/Realtime/Edge Functions sur local : impossible tant qu'une stack locale complète compatible avec le baseline du repo n'est pas fournie; le repo ne la provisionne pas.
- APNs réel : nécessite un profil/app ID et des clés de test déjà autorisés/configurés. Rien n'a été modifié.
- Revue de collisions de préflight/rollback sur le schéma officiel : impossible sans schéma cible fourni; aucun Supabase distant n'a été interrogé.

Ne déclarer Build 51 terminé qu'après correction/revue des bloqueurs SQL, validation du schéma local de test, build Xcode vert, XCTest exécutés et parcours iPhone réellement observés. Aucun de ces résultats Apple n'est revendiqué dans ce document.

## 6. Vérification préalable de livraison Apple (28 novembre 2026)

- Target app : Bundle ID `app.rork.vfshalqd7dzrrfyc7qzi1` (cohérent avec le produit NovaMeet et les données locales du projet). `MARKETING_VERSION` est `1.0.12`; j'ai préparé `CURRENT_PROJECT_VERSION = 51` dans les configurations Debug et Release de l'app. Cela ne prouve pas que ce numéro est encore disponible dans App Store Connect : l'historique Apple n'est pas accessible.
- `DEVELOPMENT_TEAM` est vide, signature automatique est sélectionnée, aucun profil/certificat ni `ExportOptions.plist` n'est fourni. L'environnement est Linux sans `security`, trousseau Apple ou dossier de provisioning profiles; la signature/distribution ne peut pas être vérifiée ni produite ici.
- `NovaMeet.entitlements` demande APNs `development`, Game Center, domaines associés et Sign in with Apple. Le profil App Store/TestFlight et les capacités Apple doivent être confirmés sur le compte développeur avant archive; aucune capability ou réglage de portail n'a été modifié.
- Aucun connecteur App Store Connect n'est disponible dans cette session. App Store Connect, traitement TestFlight, présence du build et préparation des métadonnées n'ont donc pas été consultés/édités.
- Côté Supabase, la liste disponible ne contenait que `xhievcvwjbioevrgfnqk`, un autre projet et inactif. J'ai refusé de l'utiliser. Une lecture du projet explicitement demandé `konpsvqdyqrbmcfefabu` a été refusée par Supabase (403, accès insuffisant); aucun contenu de schéma ni historique de migrations officiel n'a été lu et aucune migration n'a été envoyée. Il faut donner au compte connecté un accès en lecture au projet exact avant de vérifier l'ordre et la compatibilité distante.
- Git identifie la branche de base `arena/build-48-founder-invitations` au commit `1cab8ca`; les changements Build 51 sont dans le worktree et restent non commités. C'est bien le dépôt `/home/user/NOVAMEET-SOURCE-RECOVERY-2026-11-28`, mais la branche ne porte pas un nom Build 51. Vérifier le branchement/release source sur Mac avant l'archive; ne pas effacer ou rebaser ce worktree.
