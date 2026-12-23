# Revue finale — parrainage réservé aux fondateurs

## Fonctionnement mis en place localement

### Attribution directe OWNER

Le mécanisme OWNER existant reste indépendant du parrainage. Le correctif n’a modifié ni sa RPC d’attribution, ni la numérotation, ni les profils/comptes. Le test isolé de cette fonctionnalité a été rejoué (résultats ci-dessous).

### Liens personnels des fondateurs

- Le seul lien personnel construit est `https://<hôte NovaMeet>/r/<pseudo>`, à partir du profil du fondateur qui consulte son tableau. Il devient un Universal Link opérationnel uniquement lorsque l’AASA publiée sur cet hôte inclut `/r/*` et qu’iOS a récupéré l’association.
- Le QR est généré à partir de cette même chaîne URL et son image est partageable. Copier/partager le lien reste disponible. La correspondance est vérifiée au niveau du code; aucun scan iPhone réel n’a été réalisé.
- Les utilisateurs ordinaires n’ont plus d’entrée « Inviter des amis ». La route d’écran vérifie le rôle réel `founder`; les RPC statistiques et de création d’intent le vérifient aussi côté serveur. Le compte OWNER ne reçoit pas de lien personnel par défaut : s’il n’a que le rôle `owner`, seul le tableau global lui est exposé.
- `/i/<code>` reste exclusivement l’invitation fondateur. `/r/<pseudo>` reste le parrainage. Les AASA locales et le routeur web associent le chemin `/r/` à l’app.

### Attribution au compte créé

1. **App installée** : l’Universal Link (ou le QR) ouvre NovaMeet. La racine de l’app capture le pseudo avant l’écran de connexion/inscription.
2. **Avant une création de compte**, l’app demande au serveur un UUID d’intent temporaire, lié au fondateur résolu côté serveur; l’app ne choisit ensuite plus de propriétaire.
3. Pour l’inscription e-mail, l’intent est transmis dans les métadonnées de création. Un trigger sur `auth.users` crée le referral dans la même transaction que le nouveau compte. Pour Apple/Google, l’app prépare l’intent avant le flux fournisseur puis le réclame après authentification.
4. Le serveur vérifie que le compte a été créé après l’intent, que le fondateur possède encore le rôle `founder`, que l’utilisateur ne se parraine pas lui-même et qu’aucun referral n’existe déjà pour ce compte. Une clé primaire et l’usage unique de l’intent interdisent le double comptage et le changement de propriétaire.
5. Les compteurs lisent uniquement `public.referrals`, jamais les intents : les clics, scans et téléchargements n’augmentent aucun chiffre. Le tableau individuel est réservé au fondateur appelant; le RPC OWNER existant liste les fondateurs et ses totaux.

### Limite de l’installation App Store

Apple ne transmet pas automatiquement à une nouvelle installation le contexte dynamique du Universal Link qui a mené à l’App Store. Apple DTS décrit ce point comme une fonctionnalité d’attribution différée à demander, pas comme une API Universal Links disponible aujourd’hui ([Apple Developer Forums](https://developer.apple.com/forums/thread/762838)). Les services tiers peuvent ajouter des mécanismes de correspondance ou de presse-papiers, mais aucun ne garantit une récupération silencieuse et exacte dans tous les cas.

Parcours local retenu, sans SDK payant ni rapprochement probabiliste : la page `/r/` présente un bouton vers la fiche App Store et précise de **rouvrir le même lien après installation**. Ce n’est pas une redirection automatique : une page web ne peut pas confirmer de façon fiable et silencieuse que l’app est absente. Si la page web reste affichée, le bouton « Ouvrir NovaMeet » lance le schéma app. Aucun pseudo/code n’est à recopier. Le code n’attribue rien sur la seule visite de la page; il faut que le nouveau compte soit réellement créé après l’intent. Cette seconde ouverture est indispensable sur iOS pour éviter une fausse attribution.

## Fichiers concernés dans l’arbre de travail

**Parrainage**
- `backend/migrations-audit/54_founder_referrals_only.sql` et `54_founder_referrals_only.rollback.sql` — intents à durée limitée, validation du pseudo, trigger d’inscription, rédemption OAuth, RPC fondateur seulement, révocation des anciennes écritures client; rollback sans supprimer les referrals existants ni réactiver les RPC non sûres.
- `ci/local-pg/run-referral-founder-only.sh`, `ci/local-pg/test_referral_founder_only.sql` — tests PostgreSQL jetables.
- `ios-novameet/NovaMeet/App/RootView.swift`, `Core/AppSession.swift`, `Core/NovaLinks.swift`, `Core/Roles.swift`, `Core/Supa.swift`, `Founders/FoundersAPI.swift`, `Founders/FounderReferralBoard.swift`, `Founders/FounderSpaceView.swift`, `Founders/InvitationSheet.swift`, `Founders/NovaRewardsView.swift`, `Founders/ReferralView.swift`, `Profile/SettingsView.swift`, `NovaMeetTests/NouvelleLogiqueTests.swift` — capture d’URL avant auth, envoi/rédemption d’intent, contrôle d’accès, partage QR/lien, séparation `/i/`/`/r/` et tests Swift ajoutés.
- `web-novameet-web/src/routes/r/$code.tsx`, `src/routes/i/$code.tsx`, `src/lib/founder-referral.ts`, `src/lib/founder-referral.test.ts`, `src/lib/founder-referral.browser.test.ts`, `src/routeTree.gen.ts`, `src/routes/[.]well-known/apple-app-site-association.ts`, `src/integrations/supabase/types.ts`, `web-share/root-site/.well-known/apple-app-site-association`, `backend/types.ts` — pages web distinctes, validation du pseudo alignée serveur, tests, route/association Universal Links et types générés/clients.

**Attribution directe OWNER, conservée comme chantier local distinct**
- `backend/migrations-audit/53_direct_founder_assignment.sql` et `.rollback.sql`; `ci/local-pg/run-founder-assignment.sh`, `ci/local-pg/test_founder_assignment.sql`, `diagnostics/assign_personal_founder_readonly.sql`.
- `ios-novameet/NovaMeet/Admin/AdminAPI.swift`, `Admin/AdminFoundersView.swift`; `docs/founder-assignment-fix-review.md` — attribution OWNER et revue associée. Ce chemin reste indépendant de `/r/` et `/i/`.

**Rapports** : `docs/referral-links-fix-review.md` et `docs/founder-assignment-fix-review.md`.

## Tests réellement exécutés

- `bash ci/local-pg/run-referral-founder-only.sh` : **32 vérifications PASS** sur PostgreSQL 17 jetable; migration 50 + 54 appliquées puis rollback de 54 testé. Couvre rôle du parrain, pas de compteur au clic, validation du format de pseudo (minimum 3 caractères conforme à l’app), auto-parrainage, compte existant antérieur à l’intent, consommation à usage unique, trigger e-mail, rédemption OAuth, unicité, propriétaire immuable, compteurs 002/003, total OWNER, accès refusé aux comptes ordinaires, privilèges SQL et préservation des trois lignes de referral au rollback.
- `bash ci/local-pg/run-founder-assignment.sh` : **20 vérifications PASS** dans une base jetable (18 assertions SQL et 2 vérifications de concurrence). Vérifie la recherche OWNER par nom/pseudo/UUID, numéro libre, attribution directe, intégrité profil/e-mail, absence de notification/invitation directe, refus non-OWNER, plafond 100 et concurrence (numéros 002 et 003 attribués sans doublon).
- `cd web-novameet-web && npx --yes bun@1.3.5 install --frozen-lockfile` : dépendances installées strictement selon `bun.lock`; ni `package.json` ni le lockfile n’ont été réécrits.
- `cd web-novameet-web && npx --yes bun@1.3.5 run test` : **4 tests unitaires + 2 tests Chromium PASS**. Le premier essai navigateur a révélé des bibliothèques système absentes; Playwright Chromium et ses dépendances locales ont été installés, puis la suite complète a réussi.
- `cd web-novameet-web && npx --yes bun@1.3.5 run build` : **build web client + SSR PASS** (ce n’est pas un build iOS/49).
- `bash ci/local-pg/run-referral-founder-only.sh` : **32 vérifications PASS** sur PostgreSQL 17 jetable; migration 50 + 54 appliquées puis rollback de 54 testé.
- `bash ci/local-pg/run-founder-assignment.sh` : **20 vérifications PASS** sur base jetable (18 assertions SQL + 2 vérifications de concurrence).
- `git diff --check`, `bash -n` des deux scripts, contrôles statiques, validation JSON de l’AASA local : **PASS**.
- Correctif trouvé pendant cette passe : la validation web et Swift acceptait 2–40 caractères, alors que le serveur exige 3–30. Les deux parseurs sont maintenant alignés et les tests web/iOS correspondants sont ajoutés. Les tests web les valident; les tests Swift restent non exécutables ici.

## Contrôles publics, limites et production

- GET public de `https://novameet-j8czgwt.rork.app/.well-known/apple-app-site-association` : **HTTP 200**, bon appID, mais la version actuellement publiée ne contient pas le chemin `/r/*`. GET `https://novameet-j8czgwt.rork.app/r/founder_2` : **HTTP 404**. Donc le fallback `/r/` et l’ouverture Universal Link ne sont **pas actifs sur l’hôte publié**. Le code local ajoute `/r/*` à l’AASA et la route `/r/`, mais cela exige un déploiement ultérieur explicitement autorisé.
- Diagnostic de provenance : les changements sont assemblés sur `arena/build-48-founder-invitations`, après synchronisation fast-forward du feature branch distant. `main` et `coordination/arena-handoff` ne sont pas modifiées. Le projet web local configure un Worker Cloudflare (`wrangler.jsonc`), mais le dépôt ne contient pas de workflow de publication web. Les réponses publiques du domaine Rork portent `x-rork-route-source: kv` et `x-rork-target-kind: r2` : l’hôte observé sert une configuration Rork gérée distincte de ce checkout. L’AASA statique de `web-share/root-site` ne répond ni sur le chemin racine GitHub ni sur le chemin projet testé. Aucun job web de déploiement automatique n’a été trouvé.
- L’AASA locale a un JSON valide. L’hôte GitHub Pages associé dans les entitlements renvoie HTTP 404 à la racine AASA et à l’emplacement sous-chemin; le lien personnel de l’app utilise toutefois l’hôte Rork. Le bouton App Store sur la page `/r/` pointe vers l’app NovaMeet et son URL répond HTTP 200.
- **Correction du diagnostic Supabase précédent :** l’identifiant inactif `xhievcvwjbioevrgfnqk` venait uniquement de `list_projects` du compte Supabase connecté; aucune preuve ne le relie à l’app. La configuration iOS `Config.swift`, `ci/config.json` et les rapports de builds antérieurs pointent vers `konpsvqdyqrbmcfefabu.supabase.co`. Le client Supabase connecté n’a pas accès à ce projet : `get_project`, health et migration history ont répondu 403. Ne pas réactiver l’autre projet.
- Contrôles publics non destructifs sur le projet configuré : `/auth/v1/health` avec la clé publishable de l’app répond **HTTP 200** (GoTrue accessible). Des GET PostgREST à `profiles`, `app_roles` et `referrals` avec `limit=0` répondent `42501 permission denied` pour le rôle anon (aucune ligne lue); `/rest/v1/referral_intents` répond `PGRST205` « absent du schema cache ». Cela ne distingue pas une migration 54 non appliquée d’un cache non rechargé. Le `list_migrations`/SELECT sur `xhie...` n’est pas une preuve sur la production NovaMeet. `diagnostics/production_schema_readonly.sql` est prêt mais non exécuté faute d’accès DB autorisé.
- Le dépôt contient un workflow GitHub Actions sur runner `macos-26` et un workflow Xcode Cloud. Le workflow iOS préexistant peut archiver et son push sur `coordination/arena-handoff` peut déclencher TestFlight. Le workflow manuel `ios-tests-only.yml` est préparé dans le checkout, mais son push a été refusé par GitHub : l’application OAuth n’a pas le scope `workflow`. Il utilise `contents: read`, `CODE_SIGNING_ALLOWED=NO` et `xcodebuild test`, sans archive/upload/TestFlight; il reste non dispatché.
- Analyse statique : 53 dépend de `app_roles`, `profiles`, `auth.users`, `assert_owner()`, du verrou `100100`, de l’index unique founder_number et du trigger de bienvenue. 54 dépend des tables/referrals et fonctions créées par la migration 50, de `app_roles`, des profils et du schéma Supabase Auth. `NOTIFY pgrst, 'reload schema'` est inclus dans 54 et son rollback pour rafraîchir le cache PostgREST. Les deux harnesses restent verts. Ordre à confirmer en production par l’historique : prérequis 50/51/52 applicables, puis 53, puis 54. Les fichiers de migration, tests et application sont inclus dans le commit `5b3e94d` poussé sur `arena/build-48-founder-invitations`; le workflow iOS tests-only reste local faute du scope OAuth GitHub `workflow`.
- Le rollback 54 retire l’intent/trigger, mais ne rétablit pas toutes les définitions antérieures de la migration 50 : ce n’est pas un rollback global de l’application. Le rollback 53 rétablit l’ancienne RPC `void` qui choisit le numéro 002 en dur; ne pas l’appliquer avec le client iOS modifié ni sans procédure de restauration dédiée.
- Pas de build 49, publication, déploiement, migration Supabase ni écriture de production. Aucun test sur iPhone réel (Universal Links, QR, App Store puis réouverture) n’est possible dans ce sandbox. `swift`/`xcodebuild` ne sont pas installés; un runner macOS est défini dans GitHub, mais aucun dispatch distant n’a été effectué.
