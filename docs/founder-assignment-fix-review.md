# Correctif proposé — attribution directe du numéro fondateur

## Diagnostic confirmé

La RPC déployée insérait systématiquement `founder_number = 2`. Comme cette valeur était déjà attribuée et que `app_roles_founder_number_key` impose l'unicité, l'insertion échouait. Le client transformait ensuite tout message contenant `duplicate key` en « Ce nom d'utilisateur est déjà pris ». Le trigger `app_roles_founder_welcome` ajoutait également une notification lors de l'insertion.

## Correctif préparé

- Migration `backend/migrations-audit/53_direct_founder_assignment.sql` :
  - contrôle `assert_owner()` conservé;
  - vérifie le compte Auth et son profil non éditorial existants;
  - refuse tout utilisateur ayant déjà un rôle;
  - prend le verrou transactionnel d'allocation et choisit le plus petit numéro libre de 002 à 100;
  - renvoie le numéro effectivement attribué;
  - n'écrit aucune colonne de `profiles` ou `auth.users`;
  - neutralise la notification de bienvenue uniquement pendant cette attribution, puis restaure le réglage; le trigger reste actif pour les autres insertions fondatrices;
  - actualise la recherche OWNER pour nom affiché, nom d'utilisateur et UUID.
- `AdminFoundersView.swift` affiche le prochain numéro aperçu dans le bouton et la confirmation, puis affiche le numéro retourné par le serveur et recharge la liste/le compteur.
- `friendlyMessage` ne présente plus les doublons génériques comme un conflit de nom d'utilisateur; seuls les conflits `profiles_username_key` gardent ce message.
- Types Supabase Swift/TypeScript synchronisés. Migration de rollback fournie.

## Résultats des tests isolés

Exécution de `bash ci/local-pg/run-founder-assignment.sh` sur un cluster jetable PostgreSQL 17.12, sans connexion à Supabase ni à la production : **20 vérifications PASS**, plus la vérification embarquée de migration.

Vérifications couvertes : numéro 003 choisi avec 002 et 004 déjà pris; rôle attribué au UUID sélectionné; profil complet et e-mail inchangés; aucune notification ni invitation pour l'attribution directe; compteur et source de la liste mis à jour; recherche par nom affiché, username et fragment UUID; trigger de bienvenue toujours actif pour une insertion non directe; refus d'un membre déjà fondateur; refus d'un compte sans profil membre; refus d'un non-OWNER; plafond de 100; deux appels simultanés sérialisés aux numéros 002 et 003; rollback SQL appliqué avec succès.

## Non exécuté volontairement

- Aucune migration appliquée à Supabase production et aucune donnée de production touchée.
- Aucun build iOS/TestFlight lancé avant votre validation.
- Les nouveaux tests Swift sont ajoutés mais non exécutés ici : l'environnement courant ne dispose pas de Xcode/Swift. Ils seront exécutés avec la validation macOS une fois le correctif validé.

## Fichiers préparés

- `backend/migrations-audit/53_direct_founder_assignment.sql`
- `backend/migrations-audit/53_direct_founder_assignment.rollback.sql`
- `ci/local-pg/test_founder_assignment.sql`
- `ci/local-pg/run-founder-assignment.sh`
- `ios-novameet/NovaMeet/Admin/AdminAPI.swift`
- `ios-novameet/NovaMeet/Admin/AdminFoundersView.swift`
- `ios-novameet/NovaMeet/Core/Supa.swift`
- `ios-novameet/NovaMeetTests/NouvelleLogiqueTests.swift`
