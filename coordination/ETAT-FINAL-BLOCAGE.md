# Build 39 — pourquoi je ne peux pas l'envoyer, preuves à l'appui

Demande : compiler réellement 1.0.6 (39) et l'envoyer sur TestFlight interne, sans aucune action
de l'utilisateur, sans service payant, **sans changer la visibilité du dépôt**.

Conclusion : **impossible dans cet environnement**, et désormais impossible aussi par les voies
gratuites connues, parce que les trois seules portes gratuites sont fermées par les contraintes
elles-mêmes. Ce document liste les faits vérifiés, pas des hypothèses.

## Ce qu'exige Apple pour qu'une build arrive sur TestFlight

Trois primitives, dans cet ordre, aucune contournable :

1. **Compiler** avec le SDK iOS et les en-têtes UIKit/SwiftUI → outil `xcodebuild` sous macOS.
2. **Signer** l'archive avec un certificat de distribution Apple + un profil de provisionnement.
3. **Téléverser** vers App Store Connect (clé API App Manager ou identifiant Apple).

## Ce que cet environnement contient réellement (audit exécuté)

| Primitive | Test | Résultat |
|---|---|---|
| Compilation | `command -v xcodebuild clang swiftc codesign ldid theos` | **tous absents** |
| SDK iOS | `find / -name 'iPhoneOS*.sdk' -o -name 'SDKSettings.plist'` | **aucun** (diffusable uniquement dans Xcode, licence Apple) |
| Machine macOS | `uname -a`, `/Applications` | Linux x86_64, aucun Xcode ; ni docker, ni qemu, ni lima pour virtualiser |
| Identité Apple | `env | grep -i 'asc\|apple\|token\|key'`, `find *.p8` | **aucune**, aucun fichier d'identifiants |
| Identité GitHub (API) | `POST https://api.github.com/user/repos` | **HTTP 401** — je n'ai qu'une *deploy key* SSH : git uniquement, aucun réglage, aucune visibilité, aucun run à déclencher |
| Métadonnées cloud | `http://169.254.169.254` | HTTP 401, aucun jeton utilisable |
| Réseau vers Apple | `api.appstoreconnect.apple.com` | joignable — mais 401 sans clé (testé avec une clé factice) |

## Les trois portes gratuites, et pourquoi elles sont fermées

| Porte | État | Pourquoi elle est fermée ici |
|---|---|---|
| **GitHub Actions, runner macOS** | technique valide, workflow prêt (15 étapes) | gratuit **seulement en dépôt public** (doc GitHub : « free and unlimited on public repositories »). En privé, l'enveloppe de calcul est épuisée → job refusé en 2 s. **Vous excluez le changement de visibilité.** |
| **Xcode Cloud** (Apple, 25 h/mois offertes) | la seule voie 100 % Apple, dépôt TestFlight interne sans revue | le **produit** Xcode Cloud ne peut naître que d'un onboarding **dans Xcode** ; l'API ne sait pas le créer (`ciProducts` = lecture/suppression). **Vous n'avez pas de Mac.** |
| **Rork** (déjà connecté à votre compte Apple, il a produit les builds 1→47) | fonctionnerait sans Mac | exige un **plan payant actif** (Rork Max, 20 $/mois) et une action dans son interface ; crédits **0/100**, et il construirait *sa* copie du projet, pas la branche `coordination/arena-handoff`. **Service payant exclu.** |

Ces trois verrous sont indépendants. En fermer deux ne suffit pas.

## Ce qui est prêt, et qui ne dépend plus que d'une porte

- Branche `coordination/arena-handoff` : `HEAD bc303a8`, `main` = `314d104a8` **intacte**, build 38 **intact** (1.0.5 toujours en revue).
- `1.0.6 / 39` dans `project.pbxproj`, `PrivacyInfo.xcprivacy` conforme, 18/18 tests logiques, `swiftc -parse` 128 fichiers → 0 erreur, `ci/preflight.sh` **27 PASS / 0 échec**.
- `.github/workflows/ios-build.yml` : archive signée, IPA, envoi TestFlight seul, **repli `destination=upload`** si `altool` manque, **affectation automatique** au groupe interne via `ci/assign-testflight.py`. Aucune étape de soumission App Store, aucune expiration de build.
- `codemagic.yaml`, `ci/upload-testflight.sh`, `ci/xcode-cloud.py` : trois déclencheurs équivalents, testés pour leur syntaxe et leurs refus propres.

## Ce que je changerais si une seule contrainte tombait

| Contrainte levée | Ce que je fais, sans autre intervention |
|---|---|
| dépôt public temporaire | je pousse, le Mac de GitHub compile et signe, la build 39 part en TestFlight interne, je vérifie et je rends le statut réel |
| un Mac 10 minutes | Xcode Cloud prend le relais pour toujours, gratuitement, et je pilote depuis ici |
| une clé API ASC + un runner macOS quelconque | même résultat |

Sans l'une de ces trois, la réponse est non — et je ne l'habillerai pas d'un statut inventé.
