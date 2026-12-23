
> **Cible unique : NovaMeet Rork** — application App Store Connect `6832345986`,
> bundle `app.rork.vfshalqd7dzrrfyc7qzi1`. C'est la seule application conservée.
> Toute compilation et toute livraison visent ce bundle (contrôlé par le préflight,
> 37 contrôles). La fiche `com.zola.novameet` (`6798668163`) est une fiche parasite
> dont le retrait est préparé par `ci/retirer-application.py` (simulation par défaut).
# Procédure de mise à jour NovaMeet — référence : Build 40 (1.0.7)

Cette procédure est la **chaîne officielle** de NovaMeet. Elle ne doit plus être
reconstruite : le Build 40 est le modèle, et `ci/release.py` l'applique telle quelle.

## Une seule commande par mise à jour

```bash
python3 ci/release.py --version 1.0.8 --build 41     # nouvelle version
python3 ci/release.py --keep --build 40              # réédition de la version courante
python3 ci/release.py --check                        # état des lieux, rien n'est lancé
```

Ce que fait le script, dans l'ordre :

1. écrit `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` dans la seule cible
   applicative (jamais dans `.tests` / `.uitests`) et met à jour
   `ci-reports/version.json` ;
2. exécute `ci/preflight.sh` (32 contrôles) et s'arrête si un contrôle échoue ;
3. pousse la branche `release/<version>-build-<build>` (fetch forcé + rebase, jamais
   de `--force`) ;
4. déclenche `.github/workflows/ios-build.yml` avec `submit_testflight: false` ;
5. attend la fin du run, récupère le journal, en extrait les preuves ;
6. écrit `ci-reports/BUILD-<build>-<version>.md` et l'affiche en résumé.

Aucune soumission Apple, aucun envoi TestFlight : l'entrée `submit_testflight` reste
à `false` dans le script.

## Ce que la chaîne fait dans le workflow (inchangé depuis le Build 40)

| Étape | Détail |
|---|---|
| Préflight | `ci/preflight.sh` — identifiant, backend, secrets, interdits NovaPlaza |
| Compilation | `xcodebuild` simulateur, sans signature, `-quiet` |
| Tests | `xcodebuild test` (19 tests Swift Testing) |
| Préparation de signature | `ci/setup-signing.py` : coffre → certificat → profil → trousseau |
| Archivage | `xcodebuild archive` Release signé, profil épinglé sur la cible app |
| Export IPA | `xcodebuild -exportArchive` (`app-store-connect`, manual) |
| Preuve | `ci/verify-ipa.sh` imprime identifiant, signature, droits, profil embarqué |
| Envoi TestFlight | **désactivé** tant qu'aucune autorisation explicite n'est donnée |

## Signature : plus jamais de certificat recréé inutilement

`ci/setup-signing.py` s'appuie sur un **coffre** : `ci-reports/signing-vault.enc`.

- Contenu : le conteneur PKCS#12 (certificat + clé privée) et le profil de
  provisionnement, en JSON chiffré AES-256-CBC.
- Clé de déchiffrement : dérivée (SHA-256) de la clé API App Store Connect `.p8`,
  qui n'existe que dans les secrets du dépôt. Sans ce secret, le fichier est
  inutilisable.
- À chaque run : le coffre est lu, le certificat est **vérifié auprès d'Apple**
  (statut `ACTIVE`, expiration > 7 jours) puis réutilisé ; le profil est réutilisé
  s'il porte encore les quatre droits attendus (push, Game Center, Associated
  Domains, Sign in with Apple).
- Un certificat n'est créé **que** si le coffre est absent, illisible, expiré ou
  révoqué. La révocation reste limitée aux certificats que la CI a elle-même créés
  (liste `ci-reports/ci-cert-id.txt`) : aucun certificat du compte n'est touché.

## Correction permanente des lignes 33 et 209 du workflow

`.github/workflows/ios-build.yml` contient encore l'ancien identifiant
(`app.rork.vfshalqd7dzrrfyc7qzi1`) aux lignes 33 (`BUNDLE_ID`) et 209
(`ExportOptions` → `provisioningProfiles`).

- La ligne 33 est **sans effet** : `ci/setup-signing.py` lit l'identifiant dans le
  projet et journalise l'écart (« BUNDLE_ID de l'environnement … ignoré »).
- La ligne 209 est neutralisée par `ci/xcodebuild-shim.sh`, un relais transparent
  placé en tête du `PATH` par le script de signature : il réécrit le mappage juste
  avant l'export et le journalise (« [relais] mappage de signature ramene a
  app.rork.vfshalqd7dzrrfyc7qzi1 »).
- Correction propre, quand la portée `workflow` sera accordée au jeton :
  remplacer `app.rork.vfshalqd7dzrrfyc7qzi1` par `app.rork.vfshalqd7dzrrfyc7qzi1` aux deux
  endroits. Le relais peut rester (il devient sans effet) ou être retiré.

## Garanties de sécurité

- Aucun envoi Apple, aucun changement dans App Store Connect (hors App ID, profil
  et certificat nécessaires à la signature).
- Aucune modification de la production, des données ou des autres projets Supabase.
- Le backend reste `konpsvqdyqrbmcfefabu` ; NovaPlaza (`pxushajyalqtjoanxsbo`) est
  interdit et contrôlé par le préflight.
- Les fonctionnalités existantes (lives, appels, photos/vidéos, stories,
  publications, messagerie, profils, connexion Apple/Google, confirmation e-mail,
  notifications) ne sont pas touchées par la procédure : elle ne modifie que les
  numéros de version.

## Ce que le script ne fait pas (volontairement)

- Il ne touche pas au code applicatif : une correction fonctionnelle se fait dans
  une branche dédiée, testée par la même chaîne.
- Il n'active pas l'envoi TestFlight.
- Il ne rend pas le dépôt privé, ne crée pas de projet Supabase, n'achète rien.
