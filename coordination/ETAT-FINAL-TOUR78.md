# État final — tour 78

Branche : `coordination/arena-handoff`. Aucune action sur `main`, sur la PR #1, sur Supabase,
sur le build 38 en revue Apple. Aucun envoi TestFlight / App Store. Aucune dépense engagée.

## 1. Pourquoi aucun rapport de tests n'est revenu

**Cause unique et prouvée : le quota de minutes GitHub Actions du compte est épuisé.**

- Message GitHub reçu le 19/12/2026 à 17:21:16 (-0800) :
  « **You have used 100% of the Actions minutes included for the JessyLea78 account** ».
- Le dernier run qui a réellement tourné est `9a6c3b4` (rapport `c0e3576`, `BUILD SUCCEEDED`).
- Tous les runs suivants — `55331bb`, `3b6467b`, `b619330` — se terminent en **2 à 3 secondes**
  avec « build failed (2 annotations) » : **aucune étape ne s'exécute**. D'où l'absence de
  rapport, et l'absence du marqueur de démarrage pourtant ajouté en première étape.
- Les runners macOS consomment les minutes ×10 : les deux runs longs (compilation + simulateur)
  ont suffi à épuiser le quota.

Ce n'est donc ni le YAML (validé, 13 étapes), ni un secret, ni le code.

## 2. Tests unitaires : exécutés réellement, hors simulateur

La cible `NovaMeetTests` ne peut pas être compilée ni jouée sans runner macOS.
En attendant, les tests qui ne dépendent ni d'UIKit ni de SwiftUI ont été **réellement exécutés**
avec le toolchain Swift 6.0.3, sur les **fichiers de production** :

```
$ cd tools/swift-logic-tests && swift test
✔ Test run with 15 tests passed
```

| # | Test | Résultat |
|---|---|---|
| 1 | `reponseVideRefusee` | PASS |
| 2 | `reponseNormaleAcceptee` | PASS |
| 3 | `reponseLimite500` | PASS |
| 4 | `lesEspacesDeBordNeComptentPasDansLaLimite` | PASS |
| 5 | `badgeSousLePlafond` | PASS |
| 6 | `badgeAuDelaDuPlafond` | PASS |
| 7 | `badgeValeurIncoherente` | PASS |
| 8 | `badgeAffichage` | PASS |
| 9 | `miniatureMemeUrlMemeNom` | PASS |
| 10 | `miniatureUrlsDifferentesNomsDifferents` | PASS |
| 11 | `miniatureTailleDansLeNom` | PASS |
| 12 | `miniatureRafraichissement` | PASS |
| 13 | `inviteSearchIgnoresSurroundingSpacesAndAtSign` | PASS |
| 14 | `inviteSearchNeedsTwoCharacters` | PASS |
| 15 | `inviteSearchLabelNeverShowsAnEmptyName` | PASS |

Le 16e (`example`) est le test vide fourni par Rork : il n'affirme rien.
Deux écarts assumés, documentés dans `tools/swift-logic-tests/README.md` :
`nonisolated` retiré (Swift 6.1 requis par la CI, 6.0.3 disponible ici) et
`CryptoKit` remplacé par `Crypto` (propre à Apple). Aucune logique modifiée.

**Ce qui reste non vérifié, et que je n'annonce pas comme acquis** : la compilation de la cible
`NovaMeetTests` depuis l'ajout de `import Foundation`, et l'exécution des 16 tests dans Xcode.
Les deux exigent des minutes macOS.

## 3. Migrations 45, 46, 47 — vérifiées localement, jamais appliquées

Banc PostgreSQL 17.12, schéma reproduisant l'état réel du dépôt. **Rien n'a été appliqué à Supabase.**

| Migration | Vérification | Résultat |
|---|---|---|
| 45 (retrait AAL2) | 4 fonctions + 2 politiques traitées, rollback restaurateur des mêmes objets | cohérent |
| 46 (réponses aux stories) | `tests-lot5/run.sh` rejoué aujourd'hui | **13/13 PASS** |
| 47 (invitation par profil) | `tests-lot4/run.sh` | **20/20 PASS** |

Détail du banc 47 : non-owner refusé · OWNER invite un profil existant · note bornée à 120 ·
double invitation active refusée · profil inconnu refusé · réinvitation après consommation ·
liste OWNER exposant le pseudo · liste réservée à l'OWNER · `create_founder_invitation` intacte ·
5 contrôles statiques (colonne, FK, index, SECURITY DEFINER, aucun droit pour `public`) ·
6 contrôles après rollback (colonne, index, RPC, liste, RPC existante, invitations conservées).

**Correction apportée à la 47 pendant cette vérification** : elle utilisait `gen_random_bytes`
(pgcrypto, absent du projet) et une note de 500 caractères. Elle utilise désormais
`sha256(convert_to(raw,'UTF8'))` et une note de 120 caractères, exactement comme
`create_founder_invitation` (migration 16). Sans cette correction, la migration aurait échoué
en production.

## 4. Lots 3 et 4 — intégration vérifiée

- Groupe synchronisé Xcode 16 présent (5 entrées) : les nouveaux fichiers entrent automatiquement
  dans la cible, aucun ajout manuel au `.pbxproj`.
- Symboles utilisés par le nouveau code : tous résolus (`API.replyToStory`, `API.searchProfiles`,
  `AdminAPI.createInvitationForProfile`, `ToastCenter.show(_:error:)`, `Haptics.success`,
  `Nova.cyan/secondary/danger`, `Avatar`, `StoryReplyDraft`, `InviteSearchQuery`, `VideoThumbnailKey`).
- Aucun doublon de déclaration.
- **Bug réel corrigé** : `AdminInviteSearch` passait `profile.avatarUrl` (`String?`) à
  `Avatar(url:)` qui attend un `URL?` → `profile.avatarURL`.
- Existant conservé : la création d'invitation par jeton partageable n'est pas modifiée
  (prouvé aussi côté SQL par le test « create_founder_invitation fonctionne »).

## 5. Archive iOS et IPA

**Non générées.** Elles exigent un runner macOS, donc les mêmes minutes Actions désormais à zéro.
Aucun secret Apple n'est en cause : ils n'ont simplement pas pu être sollicités.
Le workflow les tentera automatiquement et écrira `signature_disponible: true/false` dans son
rapport, ce qui indiquera sans ambiguïté s'il manque un secret.

## 6. Ce qui est prêt pour le prochain run

Le workflow contient maintenant, poussé sur la branche :

- un **marqueur de démarrage** poussé dès la première minute (permet de distinguer
  « run non lancé » de « run bloqué ») ;
- des **tests bornés** : destination déterministe, pré-démarrage du simulateur limité à 4 min,
  alarme dure de 13 min autour de `xcodebuild`, étape plafonnée à 18 min, `continue-on-error` ;
- une **publication de rapport avec reprise** (3 tentatives, `pull --rebase`, jamais de `--force`) ;
- le statut de signature et de l'archive dans l'en-tête du rapport.

Dernier commit : voir `git log -1` sur la branche. Le prochain push après réinitialisation du
quota relancera tout automatiquement.

## 7. Contrôles supplémentaires exécutés ce tour

- **Syntaxe de l'arbre Swift complet** : `swiftc -parse` sur les 127 fichiers
  (`NovaMeet` + `NovaMeetTests`) → **0 erreur**.
  (`-enable-bare-slash-regex` nécessaire : Xcode 16.4 active les expressions régulières
  littérales par défaut, le toolchain 6.0.3 local non.)
- **Banc SQL 46 rejoué** : 13/13 PASS.
- **Banc SQL 47** : 20/20 PASS.
- **Correction de la 47** (sha256 natif, note 120) et **correction Swift** (`Avatar(url:)`)
  incluses avant ces exécutions.

## 8. Ce qui manque, précisément

Un seul élément : **des minutes GitHub Actions (runner macOS)**.
Sans elles : les 16 tests dans Xcode, l'archive et l'IPA ne peuvent pas être produits ici.
Aucun secret Apple n'est identifié comme manquant — la question n'a simplement pas pu être posée.

## 9. Sonde du quota (test réel, pas une supposition)

Après le push `39bd8a9`, GitHub a bien créé un run — et il a échoué :

```
Workflow: iOS — compilation, tests, archive et TestFlight
Duration: 3.0 seconds
Finished: 2026-12-20 02:57:09 UTC
Jobs: build failed (2 annotations)
```

Aucune étape n'est exécutée : le quota est donc **toujours** épuisé à cet instant.
Tant que ce message dure 2 à 3 secondes, il est inutile de relancer : le résultat serait identique.
