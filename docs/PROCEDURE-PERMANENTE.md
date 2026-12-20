# Procédure permanente de mise à jour NovaMeet

> Cible unique et définitive : **NovaMeet Rork** — fiche App Store Connect **NovaMeet (a4063e)**,
> identifiant `6832345986`, bundle `app.rork.vfshalqd7dzrrfyc7qzi1`.
> Aucune compilation, aucune livraison ne part sur une autre fiche (verrou `ci/config.json`,
> contrôlé par trois tests du préflight).

## 1. Le trajet, toujours le même

Un seul prompt décrit les modifications. La chaîne fait le reste :

| # | Étape | Ce qui l'exécute | Preuve produite |
|---|---|---|---|
| 1 | Analyse du projet existant | lecture du dépôt `novameet-fresh` | fichiers touchés + tests ajoutés |
| 2 | Application des changements | commit sur `release/<version>-build-<n>` | `git log` |
| 3 | Contrôles et tests automatiques | `ci/preflight.sh` (**37 contrôles**) | `Résultat : 37 PASS, 0 ECHEC` |
| 4 | Vérification des non-régressions | `xcodebuild test` + `tools/swift-logic-tests` | `Test run with N tests in M suites passed` |
| 5 | Version et build incrémentés | `ci/release.py --version X.Y.Z --build N` | `versions : A (b) -> X (N)` |
| 6 | Compilation iOS | workflow `ios-build.yml`, étape 8 | `** BUILD SUCCEEDED **` |
| 7 | Signature + export IPA | certificat `A5969YRWA3` **réutilisé** | `identifiant : app.rork.vfshalqd7dzrrfyc7qzi1` |
| 8 | Envoi TestFlight | `ci/release.py … --testflight` | `UPLOAD SUCCEEDED` + `Delivery UUID` |
| 9 | Vérification côté Apple | workflow `xcode-cloud.yml` (diagnostic ASC) | `build N — traitement=VALID` |
| 10 | Compte rendu | `ci-reports/BUILD-<n>-<version>.md` | numéro de build + résultat |

Commande unique :

```bash
python3 ci/release.py --version 1.0.9 --build 44 --testflight
```

Réédition sans changer de version : `python3 ci/release.py --keep --build 44 --testflight`.
État des lieux sans rien lancer : `python3 ci/release.py --check`.

## 2. Ce qui ne doit jamais changer

- Certificats et profils **réutilisés** : `ci/setup-signing.py` reprend le certificat du coffre
  `ci-reports/signing-vault.enc` (aucune création, aucune révocation).
- Rien n'est soumis à la revue App Store : `submit_to_app_store: false` (contrôlé).
- Les fonctionnalités existantes ne sont pas touchées : Lives, appels, messagerie, stories,
  publications, photos/vidéos, profils, notifications restent en place ; les correctifs
  n'ajoutent que des voies nouvelles.
- La branche par défaut du dépôt reste **`main`**. Pour déclencher un diagnostic ASC, elle est
  basculée sur la branche de version, puis **restaurée immédiatement** (`PATCH default_branch`).

## 3. Dérive du schéma : le contrôle qui manquait

Le backend de production (`konpsvqdyqrbmcfefabu`) ne contient pas tous les objets que le code
attend. C'est la cause de trois symptômes signalés sur le build 42 (réponses aux stories
« dans une prochaine mise à jour », invitation fondateur par profil impossible, confidentialité
d'activité absente).

Depuis 1.0.8, chaque préflight affiche la dérive, sans jamais bloquer la compilation :

```bash
python3 ci/schema-audit.py            # carte complète (49 tables, toutes les colonnes connues)
python3 ci/schema-audit.py --quick    # 7 objets critiques, 2 secondes
python3 ci/schema-audit.py --json     # rapport machine
```

Il interroge PostgREST avec la clé **publique** et distingue trois cas : table absente
(`404 PGRST205`), colonne absente (`400 42703`), objet présent (`401 42501`). Aucun droit
d'administration n'est nécessaire.

Rattrapage, dans cet ordre :

1. `backend/migrations-audit/45_remove_aal2_obligation.sql` — retire l'obligation de session
   2FA (`aal2`) de `assert_owner()`. **C'est cette migration qui bloque les invitations
   fondateur et le Centre OWNER** : en production, `assert_owner()` exige encore une session
   2FA, d'où le message « Vérification en deux étapes requise ».
2. `backend/migrations-audit/48_catch_up_prod.sql` (réversible via
   `48_catch_up_prod.rollback.sql`, validé par analyse syntaxique PostgreSQL).

Les deux sont appliquées en une seule commande :
`python3 ci/deploy-migrations.py 45 48`.

Application, au choix :

1. tableau de bord Supabase → SQL Editor → coller le fichier → Run ;
2. `SUPABASE_DB_URL='postgresql://…' python3 ci/deploy-migrations.py 48` ;
3. `SUPABASE_ACCESS_TOKEN=… python3 ci/deploy-migrations.py 48` (API de gestion).

Sans l'une de ces deux variables, `ci/deploy-migrations.py` ne modifie rien : il affiche
seulement l'état. C'est la seule étape qui exige un secret que le dépôt ne possède pas
(la clé `service_role` et la chaîne PostgreSQL ne sont pas, et ne doivent pas être, dans le code).

## 4. En cas d'erreur

1. Lire `build-simulator.log` / `build-tests.log` / `build-archive.log` de l'artefact `ios-logs`.
2. Corriger **la cause**, jamais en masquant : pas de test désactivé, pas d'écran neutralisé.
3. Relancer la même commande : `python3 ci/release.py --keep --build <n> --testflight`.
   Un numéro de build déjà consommé par Apple ne se réutilise pas : incrémenter.

## 5. Si l'envoi Apple échoue

| Message | Cause | Geste |
|---|---|---|
| `Invalid Signature` / provisioning | profil neuf pour un bundle différent | `ci/setup-signing.py` régénère **le profil seul** |
| `bundle id does not match` | cible mal réglée | préflight : « bundle principal = NovaMeet Rork » doit être PASS |
| `403 FORBIDDEN` sur TestFlight | rôle de la clé API | élévation au rôle *App Manager* (aucun impact sur l'envoi) |

## 6. Rappel de vérification finale

Un build n'est déclaré livré que si les trois preuves existent :

```
UPLOAD SUCCEEDED with no errors      +   Delivery UUID: …      (journal du run)
build <n> — traitement=VALID                                     (diagnostic ASC)
identifiant : app.rork.vfshalqd7dzrrfyc7qzi1 — version X.Y.Z (n)  (IPA inspecté)
```
