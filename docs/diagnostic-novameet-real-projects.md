# Diagnostic NovaMeet — projet Supabase, hébergement public et validation native

## Résumé exécutif

- **Projet Supabase configuré par l’app iOS :** `konpsvqdyqrbmcfefabu`, dans `ios-novameet/NovaMeet/Config.swift` via `Supa.url`. La même référence apparaît dans `ci/config.json` et les rapports de builds. La clé incluse dans l’app est de type publishable; sa valeur n’est pas reproduite ici.
- **Le projet `xhievcvwjbioevrgfnqk` n’est pas relié au code de l’app trouvé.** Il était le seul projet renvoyé par le compte Supabase connecté; le précédent diagnostic l’a pris à tort pour la production NovaMeet sans comparer l’URL codée. Le connecteur n’a pas accès au vrai projet `konps…` (403).
- **État accessible de `konps…` :** le endpoint GoTrue `/auth/v1/health` répond HTTP 200 avec la clé publishable de l’app. PostgREST répond aux requêtes sans ligne sur des permissions (42501); l’endpoint de documentation OpenAPI refuse cette clé comme « Secret API key required ». L’API `referral_intents` répond `PGRST205` (non présente dans son cache de schéma). Ces faits prouvent une réponse des endpoints, pas la santé complète de PostgreSQL ni le statut des migrations.
- **Liens publics :** le domaine `novameet-j8czgwt.rork.app` publie actuellement une AASA sans `/r/*` et la route `/r/founder_2` est HTTP 404. La route/AASA locale n’est pas publiée.
- **iOS :** pas de Xcode dans ce Linux. Le workflow manuel « tests only » ne fait ni archive, ni upload, ni push. Il reste local : GitHub a refusé son push parce que l’application OAuth manque le scope `workflow`. Aucun Xcode run n’a été lancé, conformément à la consigne de ne lancer aucun build.
- Le feature branch a été synchronisé fast-forward avec le remote puis le commit `5b3e94d` (39 fichiers : SQL 53/54, rollbacks, tests et code) a été poussé sur `arena/build-48-founder-invitations`. Le workflow GitHub reste local car le push de ce fichier exige le scope OAuth `workflow`. Aucun build, TestFlight, déploiement, migration ou écriture/suppression Supabase n’a été effectué.

## 1. Identification Supabase

### Ce que disent les sources locales

- `ios-novameet/NovaMeet/Core/Supa.swift` initialise son client avec `Config.EXPO_PUBLIC_SUPABASE_URL` et `Config.EXPO_PUBLIC_SUPABASE_ANON_KEY`.
- L’URL définie dans `ios-novameet/NovaMeet/Config.swift` a pour host `konpsvqdyqrbmcfefabu.supabase.co`. Elle correspond à la référence utilisée dans `ci/config.json`, les rapports antérieurs et les scripts/tests du dépôt.
- La clé a été vérifiée uniquement par classe de préfixe (publishable); ni sa valeur ni aucun secret ne sont affichés.
- Le package `web-novameet-web` n’a pas de client Supabase ni d’URL Supabase dans son code/config scanné. Il sert la page de fallback; l’attribution est ensuite faite par l’app et le serveur. `web-novameet-web/src/integrations/supabase/types.ts` est un fichier de types, pas une configuration de connexion.

### Pourquoi `xhie…` a été consulté

`list_projects` du compte connecté n’a renvoyé que `JessyLea78`, ref `xhievcvwjbioevrgfnqk`, statut `INACTIVE`, région `eu-west-1`, moteur PostgreSQL 17.11. Le premier diagnostic a confondu « seul projet visible par le connecteur » avec « projet utilisé par NovaMeet ». C’était une erreur de sélection de projet : aucun host correspondant n’a été trouvé dans la configuration de l’app. Aucune action de restauration n’a été tentée.

Pour `konpsvqdyqrbmcfefabu`, les appels de métadonnées `get_project`, health et migration history du connecteur ont été refusés en **403**. Le compte connecté ne semble pas avoir les droits de gestion de ce projet/organisation; aucun historique de migrations ne nous a donc été remis par le Management API.

### Contrôles publics en lecture seule sur le vrai host

Effectués en utilisant seulement la clé publishable de l’app dans des en-têtes HTTP; aucune clé n’est reproduite et aucune ligne utilisateur n’a été demandée :

- `GET /auth/v1/health` → **200**, GoTrue répond.
- `GET /rest/v1/profiles?select=id&limit=0` → **401 / PostgreSQL 42501 permission denied** pour `anon`.
- Même résultat pour `app_roles` et `referrals`. Ce sont des demandes sans lignes; la réponse peut être la politique attendue de moindre privilège et ne prouve pas une panne pour un utilisateur authentifié.
- `GET /rest/v1/referral_intents?select=id&limit=0` → **404 / PGRST205**, table absente du cache PostgREST.
- `GET /rest/v1/` avec la clé publishable → refus « Secret API key required » pour la documentation OpenAPI. Aucun secret/service-role n’a été recherché ou utilisé.

**Interprétation prudente :** Auth est publiquement joignable et PostgREST traite des requêtes. Le schéma réel reste non certifié. `referral_intents` dans le cache signifie soit que 54 n’a pas été appliquée à `konps…`, soit que PostgREST n’a pas rechargé son cache après création. L’accès disponible ne permet pas de distinguer les deux.

Le fichier `diagnostics/production_schema_readonly.sql` est une inspection catalogue en transaction read-only, sans lecture de lignes de compte/profil. Elle n’a pas pu être exécutée contre la base car le rôle de management manque d’accès et le SQL direct n’est pas disponible.

## 2. Rork, route `/r/` et AASA

### Ce qui est établi

- `Supa.webHost` définit `novameet-j8czgwt.rork.app`; c’est donc l’hôte canonique généré pour les liens iOS.
- Les GET publics les plus récents donnent :
  - `/.well-known/apple-app-site-association` → **200**, appID `RDJBD672X4.app.rork.vfshalqd7dzrrfyc7qzi1`, chemins `/p/*`, `/i/*`, `/auth/callback`, **pas `/r/*`**.
  - `/r/founder_2` → **404**.
- Les réponses portent `x-rork-route-source: kv` et `x-rork-target-kind: r2`; la réponse courante est servie par l’infrastructure gérée Rork. Le slug visible de l’application dans le host est `novameet-j8czgwt`.
- Le commit de correction `5b3e94d` est sur la branche locale et le remote `arena/build-48-founder-invitations`; le workflow iOS tests-only est un fichier non suivi localement en raison du scope OAuth manquant. `web-novameet-web` contient une config Worker Cloudflare, mais pas de workflow web de publication dans ce dépôt; elle ne prouve pas que ce Worker alimente l’hôte Rork.
- `web-share/root-site/.well-known/apple-app-site-association` répond 404 aux URL GitHub Pages racine et sous-chemin testées. Aucun lien DNS/Pages ne prouve que ce fichier est réellement publié. L’hôte GitHub est aussi dans les entitlements, mais l’AASA publique correspondante n’a pas été trouvée.

### Cause et prochaine publication (non effectuée)

La source locale n’est pas automatiquement synchronisée avec le stockage Rork publié; le dépôt ne contient pas de job web de déploiement et aucune publication n’a été autorisée. Le propriétaire du projet Rork identifié par son slug doit publier la route `/r/$code` et le handler AASA depuis la source validée (ou fournir le vrai pipeline source→Rork). Le compte/dashboard Rork n’est pas connecté ici, donc le mécanisme UI/API interne exact et l’identité du propriétaire ne peuvent pas être vérifiés.

Après autorisation, le contrôle public devra confirmer, avant les essais iPhone : (1) `/r/<pseudo>` HTTP 200 avec un CTA App Store et consigne de rouvrir le même lien; (2) AASA HTTP 200 `application/json`, appID exact, `/r/*` **et** `/i/*`; (3) QR décodé égal à l’URL canonique `/r/<pseudo>`. Le processus détaillé est dans `docs/novameet-public-links-publication-checklist.md`.

## 3. Cohérence des migrations et clients

- **53** : remplace `assign_personal_founder(uuid)` par une RPC renvoyant `integer`, garde l’autorisation OWNER, alloue sous verrou le plus petit numéro libre et laisse profils/e-mails inchangés. La couche iOS Admin attend le numéro retourné; l’application et la migration doivent être déployées dans le bon ordre (migration avant le client qui attend cette signature).
- **54** : ajoute l’intent et le trigger Auth, la rédemption OAuth, les garde-fous de referral, et garde `/i/` distinct de `/r/`. Les fonctions iOS correspondent aux RPC locales. Le web fallback ne parle pas directement à Supabase.
- Une correction locale a ajouté `NOTIFY pgrst, 'reload schema'` à 54 et à son rollback : sans cela les nouvelles fonctions/table peuvent rester absentes du cache PostgREST après une migration. Cela peut expliquer le `PGRST205` observé si 54 a été appliquée sans refresh; ce n’est pas une preuve que la migration est appliquée.
- Dépendances constatées localement : 53 exige les objets historiques OWNER (`assert_owner`, `app_roles`, profil membre, index unique du numéro et trigger de bienvenue). 54 dépend des objets de referrals créés en 50 et de Supabase Auth. Ordre candidat : vérifier l’historique réel et les prérequis 50–52, puis 53, puis 54. La compatibilité avec le schéma courant de `konps…` **ne peut pas être confirmée** sans lecture catalogue autorisée.
- Rollbacks non exécutés. Le rollback 53 restaure la signature historique `void` et le choix 002 en dur; ne pas l’appliquer avec le client iOS modifié. Le rollback 54 supprime les intents, mais ne restaure pas toutes les définitions de 50.

## 4. Tests

- `bash ci/local-pg/run-founder-assignment.sh` : **20 vérifications réussies**, PostgreSQL jetable.
- `bash ci/local-pg/run-referral-founder-only.sh` : **32 assertions réussies**, PostgreSQL jetable; migration 54 et rollback, y compris après l’ajout du reload PostgREST.
- Web : `npx --yes bun@1.3.5 run test` — **4 unitaires + 2 Chromium réussis**; `npx --yes bun@1.3.5 run build` — client et SSR réussis. Smoke test local réel en Chromium : `/r/founder_2` renvoie 200, affiche `@founder_2`, conserve le CTA App Store et le schéma `novameet://r/founder_2`, affiche l’instruction de réouverture, sans erreur navigateur. L’AASA locale renvoie 200 JSON avec l’appID attendu et `/r/*` + `/i/*`.
- `git diff --check`, syntaxe des harnesses et validations statiques : réussis.
- iOS : **aucune compilation ni aucun test Xcode exécuté**. L’environnement est Linux sans `swift`, `xcodebuild` ou `xcrun`.
- `.github/workflows/ios-tests-only.yml` : déclenchement manuel uniquement, `contents: read`, `CODE_SIGNING_ALLOWED=NO`, `xcodebuild test`, sans archive, upload, push ou TestFlight. Le fichier reste dans le checkout local; le push distant a explicitement échoué faute du scope OAuth GitHub `workflow`. Il n’a pas été dispatché ni exécuté.
- Aucun test iPhone réel; aucun accès Rork de publication; aucune écriture/suppression Supabase; aucune migration appliquée; aucun build 49.
