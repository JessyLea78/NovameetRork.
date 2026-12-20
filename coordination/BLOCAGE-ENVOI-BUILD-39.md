# Envoi de la build 39 sur TestFlight — audit de faisabilité et blocage

Date de l'audit : exécuté dans l'environnement Arena (Debian 13, x86_64).
Verdict : **je ne peux pas envoyer la build 39 depuis cet environnement.** Deux verrous
indépendants, tous deux liés à votre compte Apple. Aucune build n'a été lancée, aucun envoi
simulé, rien n'a été soumis.

---

## 1. Ce que j'ai réellement testé, avec le résultat brut

| Vérification | Commande | Résultat |
|---|---|---|
| Système | `uname -a` | `Linux … x86_64` — pas de macOS |
| Chaîne Apple | `command -v xcodebuild xcrun codesign security altool notarytool` | **tous absents** |
| SDK / simulateur | `ls /Applications/Xcode*.app` | **aucun** |
| Virtualisation macOS | `command -v docker podman qemu-system-x86_64 lima colima` | **tous absents** — et virtualiser macOS n'est licite que sur du matériel Apple |
| Clé d'API App Store Connect | `find / -iname 'AuthKey_*.p8'`, `env | grep -i asc` | **aucune** |
| CLI Rork (qui construisait les builds précédents) | `command -v rork`, `~/.rork/auth.json` | **absent** ; session expirée le 2026-12-16, et crédits à **0/100** |
| Réseau sortant | `curl appstoreconnect.apple.com` | 200 — le réseau n'est pas le problème |
| Secrets présents côté GitHub | `grep secrets.* .github/workflows` | `ASC_API_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID` sont **déjà** référencés |
| Runner macOS GitHub Actions | dernier run `52af657`, 19/12 20:01 UTC | **échoue en 2,0 s** — le job ne démarre pas |

## 2. Les deux verrous

**Verrou A — une machine macOS avec Xcode.** Un `.ipa` signé ne peut être produit que par la
chaîne Apple (compilation + signature avec votre certificat de distribution). Cet environnement
est Linux : aucun Xcode, aucune VM possible. Tous les runners macOS gratuits (GitHub Actions,
Codemagic, Bitrise, Xcode Cloud) exigent un compte — c'est le seul point où votre intervention
est structurellement requise, et aucune solution libre sans compte n'existe.

**Verrou B — l'accès à votre compte Apple.** Apple n'accepte aucun envoi vers App Store Connect
sans une clé d'API (rôle App Manager) ou votre identifiant + mot de passe d'application.
Cette clé est un secret qui vous appartient : elle ne doit pas transiter par ce chat (règle
que vous avez fixée, et je la maintiens). Sans elle, même avec un Mac, l'envoi est impossible.

## 3. Ce qui est prêt, et qui ne dépend plus que d'un déclencheur

- `ci/preflight.sh` → **27 contrôles, 0 échec** (1.0.6/39, manifeste, migrations, absence de toute soumission App Store).
- `.github/workflows/ios-build.yml` → archive signée + IPA + envoi TestFlight, aucun `--submit-app`,
  utilise les 4 secrets déjà référencés : **zéro configuration à faire**.
- `codemagic.yaml` → même chose en 1 clic, 250 min macOS/mois, sans carte bancaire.
- `ci/upload-testflight.sh` → même chose en 1 commande sur n'importe quel Mac.
- Codes : 18/18 tests logiques PASS, `swiftc -parse` 128 fichiers → 0 erreur, build 38 et `main` intacts.

## 4. Les trois seules voies, classées par effort pour vous

| Voie | Ce qu'il vous reste à faire | Coût | Délai |
|---|---|---|---|
| **A. GitHub Actions** (déjà configuré) | **rien**, hormis lever le blocage des minutes macOS (quota épuisé ; reset gratuit au 1er du mois) | 0 € | au reset, puis ~15 min |
| **B. Codemagic** | **1 connexion** GitHub + coller Key ID / Issuer ID / `.p8` une fois | 0 € (sans carte) | immédiat, ~20 min |
| **C. Un Mac** (le vôtre, un ami, un cybercafé) | exporter la clé API puis `bash ci/upload-testflight.sh` | 0 € | immédiat, ~20 min |

Aucune ne permet l'envoi sans que vous ayez, une seule fois, autorisé l'accès à votre compte
Apple. Ce n'est pas une limite de mon outillage : c'est la conception d'Apple.

## 5. Engagement

Je n'ai **pas** envoyé la build 39, et je ne le prétendrai jamais. Dès que l'un des trois
verrous tombe, j'exécute la totalité du reste sans autre question : compilation, tests, archive,
IPA, dépôt App Store Connect, vérification du traitement par Apple et de l'affectation aux
testeurs internes — sans toucher au build 38, sans publication App Store, sans dépense.
