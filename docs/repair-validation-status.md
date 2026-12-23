# NovaMeet — état de la réparation et validation

Date de l’intervention : 28 novembre 2026. Branche de travail : `arena/build-48-founder-invitations`.

## Protection appliquée

- Aucun accès SQL utile à la production n’a été obtenu; aucun changement de production, de compte, de profil, de numéro, d’invitation, de notification ou de referral n’a été fait.
- Migration 53 non modifiée. Migration 54 non déployée et non modifiée.
- Aucune compilation iOS, TestFlight ou publication App Store lancée.
- Le fichier local non suivi `.github/workflows/ios-tests-only.yml` est laissé intact et hors commit.

## Attribution directe

Le code de migration 53 déjà présent choisit le plus petit numéro libre de 002 à 100 sous verrou transactionnel. Les tests PostgreSQL jetables confirment l’allocation de 003 avec 002/004 occupés, l’unicité, la limite 100, le refus des rôles existants/non-OWNER et la sérialisation de deux attributions simultanées. Le client iOS reçoit le numéro serveur et réconcilie les erreurs de décodage avec la liste autoritaire avant d’afficher un échec; l’écran recharge compteur et liste après l’opération.

La recherche OWNER est étendue en migration additive 55 aux prénoms/noms, en plus du pseudo, nom affiché et UUID. Cette migration n’a pas été déployée.

## Invitations ciblées

Le défaut du chemin existant est établi dans le code versionné : la RPC de migration 47/48 crée une ligne `founder_invitations`, mais n’insère aucune notification destinée au compte cible et ne met en place aucun cycle d’acceptation/refus exploitable. L’ancien fallback iOS créait un jeton générique puis tentait un DM; ce n’est pas une preuve d’envoi ni une invitation réellement livrée à l’inbox. Il a été retiré du chemin d’exécution : une RPC manquante produit maintenant une erreur explicite sans création de jeton ni doublon.

La migration additive 55 préparée crée une cible UUID explicite, la notification in-app dans la même transaction, une inbox recipient-only, des RPC v2 de vue/acceptation/refus, une allocation atomique du prochain numéro et des notifications de résultat à l’OWNER. L’appel APNs est un transport séparé et best-effort; l’interface ne prétend pas qu’un push est livré. La migration inclut des tests d’autorisation, de non-duplication, de réception, de refus/acceptation, de non-confusion avec le parrainage et de conservation de 13 invitations historiques annulées en environnement jetable.

**Blocage de production :** la migration 55 n’est pas appliquée (et toute application nécessite une approbation distincte). La fonction de création peut exister sur l’instance actuelle mais le connecteur Supabase a refusé l’accès au projet autorisé (`403`); la liste de projets disponible ne contenait pas `konpsvqdyqrbmcfefabu`. Il est donc impossible dans cette session de prouver la réception/acceptation de bout en bout en production ou de diagnostiquer exactement les 13 lignes historiques. Aucune ligne n’a été réactivée, supprimée ou modifiée.

## Web / Universal Links

Le code versionné contient `/r/:code`, `/i/`, `/i/:code`, la page d’accueil avec le lien App Store et le handler AASA avec `/r/*`, `/i/*`, `/p/*` et `/auth/callback`. Validation sur le serveur Vite local : `/r/founder_2`, `/i/ABCD2345`, `/auth/callback`, `/p/<uuid>`, `/` répondent 200; `/i/` normalise en `/i` et répond 200; l’AASA répond `application/json` et contient les quatre règles.

Validation publique Rork au 28 novembre 2026 : `/r/founder_2` 404; `/i/` redirige vers `/i`, qui répond 404; `/i/ABCD2345` 200; l’AASA 200 mais ne contient pas `/r/*`; la page d’accueil est obsolète (« bientôt sur l’App Store ») et n’affiche pas le bouton de téléchargement. Aucun accès au panneau Rork n’est disponible ici; rien n’a été publié. Procédure concrète : ouvrir dans Rork le projet propriétaire de `novameet-j8czgwt.rork.app`, puis **⋯ → GitHub → Connect**, connecter `JessyLea78/NovameetRork..` à la branche `arena/build-48-founder-invitations`, vérifier que l’aperçu intègre le commit final, ensuite utiliser **Publish → Publish to web / Publish latest version**. Il faut enfin revérifier par HTTP les routes et l’AASA listées ci-dessus; une synchronisation Git ne vaut pas publication.

Universal Links iOS réels (application installée/signée, association Apple cachée/cachée par iOS) n’ont pas été vérifiés. Aucun build iOS n’a été lancé conformément à la demande.

## Tests réellement exécutés

- `bash ci/local-pg/run-founder-assignment.sh` : PASS, PostgreSQL 17 jetable, migration 53 appliquée et rollback testé; couvre contrôle OWNER, unicité, limite 100, non-modification du profil/e-mail, refresh source et concurrence.
- `ci/local-pg/run-founder-invitation-delivery.sh` : PASS, PostgreSQL 17 jetable; couvre migration 55, historique annulé non altéré, notification créée, exact recipient, search, doublon en concurrence, lecture, acceptation/refus, non-OWNER, indépendance des referrals et allocations concurrentes 003/004.
- `ci/local-pg/run-referral-founder-only.sh` : PASS; scénarios locaux d’intents, auto-parrainage, double attribution et indépendance de l’OWNER.
- Web : `npm run test` PASS (4 tests Vitest + 2 tests Chromium); `npm run build` PASS (client et SSR).
- Tests Swift : non exécutables dans l’environnement courant (`swift` absent). Tests Xcode/iOS non lancés.

## Commit

Commit de réparation : `18dbd1b` (`fix: deliver targeted founder invitations`), poussé sur `origin/arena/build-48-founder-invitations`. Le fichier local non suivi `.github/workflows/ios-tests-only.yml` est resté hors commit. Aucune publication vers Rork ni déploiement Supabase n’a été effectué.
