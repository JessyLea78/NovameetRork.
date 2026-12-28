# NovaMeet — audit d’infrastructure et plan de continuité

**État au 28 novembre 2026.** Audit limité aux sources du dépôt, aux vérifications CI observées et aux accès disponibles pendant cette session. Aucune migration ni modification de production n’a été exécutée.

## Conclusion exécutive

L’application iOS utilise actuellement **un seul plan de données Supabase** : authentification, REST/Postgres, Realtime et Storage sont configurés autour de `Supa.base`/`Supa.client`. Les écritures média sont envoyées directement depuis le téléphone vers Supabase Storage (`media` public pour avatars/bannières, `private-media` pour publications, Stories et messages). Le dépôt ne contient pas d’implémentation iOS de réplication vers R2, Appwrite ou un second Supabase, ni de basculement multi-écriture vérifiable.

Un incident déjà observé dans les tests renvoie HTTP 402 avec `exceed_cached_egress_quota` depuis le contrôle de santé Supabase. C’est une preuve du dépassement/refus de **cached egress** à cette date, pas une mesure complète de la consommation du projet ni l’explication de chaque média absent. Les appels de lecture des deux projets communiqués ont été refusés par le connecteur (403); `list_projects` ne donne accès qu’à un projet différent et inactif `xhievcvwjbioevrgfnqk`. Il n’est donc pas possible de confirmer les quotas, le schéma, les comptes, les objets, les politiques, les historiques de migration ou l’état Auth des deux projets visés depuis ces accès.

**Aucune donnée n’a été copiée.** Aucun compte, objet Storage, ligne de production, quota ou configuration serveur n’a été modifié.

## Architecture observée dans le dépôt

- `ios-novameet/NovaMeet/Core/Supa.swift` construit un client Supabase principal. La clé embarquée acceptée est publishable/anon; les préfixes `sb_secret_` sont explicitement refusés par l’app. L’Auth, le client data et les en-têtes d’identité agissante sont tous liés à ce projet.
- `ios-novameet/NovaMeet/Core/Media.swift` téléverse les photos via Supabase Storage et les vidéos par requête HTTP depuis fichier, avec JWT utilisateur. Pas de client R2/Appwrite ni de couche de basculement en lecture/écriture détectée. Les données restent référencées par les chemins/buckets Supabase.
- Les médias privés nécessitent des URL signées; rendre tout le bucket public ou mettre en cache sans séparation des utilisateurs exposerait des contenus privés.
- `diagnostics/build53_backend_readonly.sql` est un diagnostic de catalogue en lecture seule; il n’a pas été exécuté sur le projet cible. Les migrations de stockage/history du dépôt sont proposées/auditables; elles ne sont pas une réplication opérationnelle.
- Recherche du dépôt : aucune implémentation de réplication Cloudflare R2/Appwrite ou d’une cible Supabase de secours n’a été trouvée dans les sources d’exécution iOS. Les références Cloudflare du site web et du verrou de dépendances ne constituent pas une sauvegarde des médias NovaMeet.

## Risques réels et limites de coût

1. **Défaillance corrélée** : si le quota/rest/storage du projet principal bloque, les sessions et opérations qui en dépendent échouent ensemble. Un second projet vide ne rétablit ni les comptes ni les données; le basculement serait dangereux.
2. **Médias** : tant que les objets ne sont pas recopiés, les URL/paths de l’app ne sont pas récupérables par R2 ou Appwrite. Les médias privés ne doivent pas devenir publics pour contourner le quota.
3. **Free ≠ garantie d’HA** : la page tarifaire Supabase indique, pour le Free, 500 MB DB, 5 GB egress et cached egress, 1 GB Storage, ainsi qu’une mise en pause après une semaine d’inactivité; les sauvegardes automatiques et PITR ne sont pas incluses [Supabase Pricing](https://supabase.com/pricing). Elle ne garantit donc ni capacité sociale durable ni absence de panne/quota.
4. **R2 sans dépense garantie impossible à promettre** : le niveau gratuit R2 affiché inclut 10 GB-month, 1 M requêtes Class A et 10 M Class B; au-delà, le stockage et les requêtes sont facturés, même si l’egress R2 est gratuit [Cloudflare R2 pricing](https://developers.cloudflare.com/r2/pricing/). Aucun compte ne peut être déclaré protégé contre toute facturation sans mesurer l’usage et configurer/valider les limites côté compte.
5. **Backups Supabase Free** : les backups automatiques de base/PITR ne sont pas fournis sur Free; la documentation recommande des exports réguliers hors site [Supabase database backups](https://supabase.com/docs/guides/platform/backups).
6. **Basculement Auth** : changer de projet modifie l’émetteur/secret JWT et les URL Auth/Storage/Realtime. Même avec IDs et mots de passe migrés, les sessions actives peuvent nécessiter une réauthentification. Il ne faut pas basculer avant tests d’accès réels et parité.

## Réponse à « pourquoi le quota a-t-il été dépassé ? »

Cause concrète directement observée : le test réseau de `52197403117` a reçu **HTTP 402 `exceed_cached_egress_quota`** du endpoint de santé. Le test a depuis été rendu opt-in pour que la CI ne dépende pas d’une sonde de service externe. Sans accès au tableau Usage/quotas/logs du projet `konpsvqdyqrbmcfefabu`, on ne peut pas distinguer avec certitude la part des miniatures, vidéos, URLs signées, répétitions réseau ou autres consommateurs, ni obtenir le volume et la période exacts. La cause de quota ne doit pas être confondue avec les erreurs App Groups du build iOS.

## Plan technique concret, sans coût imposé et sans coupure

### A. Mesurer et limiter l’impact — code/compte existant

- Enregistrer pour l’administrateur uniquement les compteurs agrégés : egress/cached egress, stockage, DB, nombre d’échecs par service, taille vidéo, taux de cache hit; aucun identifiant utilisateur, URL signée ou légende dans les alertes.
- Seuils d’alerte internes 60/80/95 %, plus notification à l’administrateur uniquement. Une réponse 402/429/5xx déclenche backoff exponentiel avec jitter et une erreur utilisateur neutre; ne jamais afficher détails de quota ou secrets.
- Garder les brouillons et médias en attente dans un outbox local chiffré, avec statut de reprise, hash, et idempotency key. Un upload non confirmé ne doit pas effacer le fichier local; une suppression est terminée seulement après confirmation serveur.
- Servir les photos/vidéos par miniature adaptative et pagination; éviter la prélecture de vidéos non visibles; réutiliser les URLs jusqu’à expiration tout en séparant le cache public et privé.

### B. Réplication de données / DR

- Source de vérité : principal. Préparer sur le secondaire le schéma et rôles compatibles, sans endpoint de production ni basculement client.
- Export initial cohérent des schémas, extensions, fonctions, triggers, grants, RLS, Auth (`users`, `identities` et facteurs disponibles), puis tables publiques; conserver IDs, FK, dates et séquences. Les mots de passe ne sont préservés que si l’outil d’export/import Supabase autorisé le permet et si les hachages Auth sont validés; sinon exiger une réauthentification contrôlée, ne jamais exporter les mots de passe en clair.
- Calculer manifests de tables (`count`, clés min/max, checksums par lots) et objets (`bucket`, chemin exact, octets, MIME, SHA-256). Répéter le contrôle après import et consigner un waterline de réplication.
- Pour l’incrémental, préparer un outbox/CDC durable et idempotent avec `event_id`, transaction source, retries, dead-letter et observabilité. Sur Free, ne pas supposer que les pipelines gérés/HA/PITR sont disponibles; exécuter un prototype de charge/retard et de rattrapage avant d’en faire la promesse.
- Basculement contrôlé uniquement après parité vérifiée, tests Auth/RLS/realtime/storage, approbation et courte fenêtre de gel des écritures ou double-écriture validée. Une destination vide ou en retard reste interdite en lecture comme en écriture; rollback documenté.

### C. Médias, CDN et récupération

- Copier en flux depuis les buckets Supabase vers les mêmes clés/chemins dans `novameet-media-backup`; ne jamais modifier la source. Stocker hash, taille, MIME, bucket d’origine, propriétaire logique et horodatage dans un manifeste.
- R2 comme miroir de médias, jamais comme remplacement silencieux de Storage : clés administrateur uniquement côté Worker/serveur, bucket privé par défaut. Pour les objets publics, cache CDN à long TTL sur chemins immuables versionnés; pour les privés, Worker vérifie le JWT/ACL avant de délivrer une URL courte, avec `Cache-Control private` et cache partitionné correctement. Une réponse cachée ne doit jamais traverser les utilisateurs.
- Appwrite est une seconde destination optionnelle tant que ses identifiants, limites, permissions et coûts ne sont pas audités; ne pas copier à deux stockages sans idempotence et vérification de parité.
- Récupération : restauration d’un objet à son chemin d’origine au moyen du manifest; les lignes référentielles ne changent pas avant un exercice de lecture sur copies de test.

### D. Livraison et exploitation

- Aucun changement de quota, plan, domaine, bucket, RLS, clé, schéma de production ni transfert de données n’a été effectué durant cet audit. Pour débloquer le signing Build 53, le run `52218057526` a enregistré dans le compte Apple l’App ID exact lu du projet `app.rork.vfshalqd7dzrrfyc7qzi1.share` et activé sa capacité `APP_GROUPS`; c’est une modification de métadonnées de signature Apple, pas une modification des données ou de l’URL de l’app. Le plan DR ci-dessus reste au stade de préparation, faute d’accès serveurs sûr.
- Ne jamais inclure `service_role`, clés S3/R2 ou Appwrite API key dans l’app iOS, le repo, les logs CI ou les requêtes de diagnostic; les secrets doivent vivre dans un coffre de fonctions serveur et être rotatifs.

## Migration demandée — état réel

- Source et destination indiquées par la propriétaire, avec comptes et nombres annoncés (52 Auth, 64 profils) : **non vérifiés** par l’outil.
- Les appels Supabase en lecture aux deux références `konpsvqdyqrbmcfefabu` et `uarvcwrvizinkmgosgqr` ont répondu 403; la liste de projets connectée ne montre ni l’une ni l’autre. Je n’ai donc pas d’accès au dump/Auth, aux objets Storage ni à un service-role permettant une copie intégrité-contrôlée.
- Connecteurs Cloudflare et Appwrite non proposés dans cette session; aucun accès de compte ou secret de bucket n’est disponible ici. Aucun transfert Auth, données ou média n’a été tenté. R2 et le projet Appwrite restent non vérifiés.
- **Migration non effectuée, zéro élément transféré vérifié.** La sécurité a été préservée en n’inventant pas de credentials et en ne touchant pas au principal.

## Build 53 — signature

- `52203149604` : tests 70/70, archive en échec sur App Groups et Team extension.
- `52209719004` : préflight 38/38, build simulateur réussi, XCTest 70/70; échec signature, App ID Share absent.
- `52218057526` : préflight 38/38, build simulateur réussi, XCTest **70/70**. Le workflow a enregistré le Bundle ID Share exact trouvé dans les deux configurations Xcode, `app.rork.vfshalqd7dzrrfyc7qzi1.share`, et activé `APP_GROUPS`. Il a créé un profil host dont le groupe `group.app.rork.vfshalqd7dzrrfyc7qzi1` est vérifié. Le profil Share ne contient pas le groupe; la CI a rejeté le profil et s’est arrêtée avant archive. Aucun IPA ni envoi TestFlight.
- Commit CI poussé pour ce run : `29d4f2e`. Team `RDJBD672X4` est injectée dans les deux configurations de l’app et de l’extension. La configuration Share Debug/Release est iPhone-only (`TARGETED_DEVICE_FAMILY=1`). Ces équipes/réglages sont définis par le script; le binaire IPA réel ne peut pas encore les confirmer.
- Vérifications CI du run : **70 XCTest OK** avant la signature. Vérifications locales ajoutées après cet arrêt : **8 tests Python OK**, `py_compile`, `bash -n` des scripts de signature/IPA et `git diff --check`. Le mappage neutre des erreurs quota, son test XCTest, le vérificateur strict du Team/App Group dans l’IPA et l’audit sont poussés sur la branche dans les commits `f7f5f66` et `5348147`; ils n’ont pas encore été compilés sur un runner macOS.
- Le schéma public ASC expose les clés de réglage `ICLOUD_VERSION`, `DATA_PROTECTION_PERMISSION_LEVEL`, `APPLE_ID_AUTH_APP_CONSENT`, pas de clé de liaison du groupe [Apple CapabilitySetting](https://developer.apple.com/documentation/appstoreconnectapi/capabilitysetting). La propriétaire confirme désormais l’association dans Developer Portal, mais cette modification n’est pas directement observable depuis la session.
- Correctif poussé après `ff020ff` : commit `ceffae6`. La préparation signature vérifie maintenant, pour profils host et Share, le Bundle ID exact (application-identifier non wildcard), l’identifiant de Team et l’entitlement Team `RDJBD672X4`, l’App Group concret et que le profil est bien distribution App Store. Un mauvais `APPLE_TEAM_ID` arrête le script avant tout appel de signature. Aucun profil non conforme n’est accepté.
- Résultat de tests locaux après correctif : suite Python **14/14**, `py_compile`, `bash -n`, `git diff --check` réussis. Ces tests utilisent des profils synthétiques; ils ne prouvent pas encore que le portail Apple a généré un profil conforme.
- Il n’a pas été possible de régénérer le profil ni de déclencher GitHub Actions depuis cette session (connecteur GitHub non disponible, CLI `gh` absent). Donc le nouveau profil Share, l’archive, l’IPA et le traitement TestFlight restent non vérifiés. Le workflow complet doit être lancé sur `build/53-correction` avec `submit_testflight=true`; il crée et valide les profils host/Share avant l’archive, et s’arrête sans contournement si une assertion échoue.
