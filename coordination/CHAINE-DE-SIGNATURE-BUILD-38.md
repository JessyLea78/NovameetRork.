# Comment le build 38 a été signé et téléversé — et pourquoi ces accès ne sont pas réutilisables ici

Enquête demandée : retrouver la chaîne qui a produit la mise à jour précédente, puis la réutiliser
pour le build 39. Voici ce que la machine et le dépôt contiennent réellement, et la conclusion.

## 1. La chaîne du build 38 : Rork, pas GitHub

| Preuve | Détail |
|---|---|
| `rork.json` à la racine du dépôt | `"$schema": "https://rork.com/schema/rork.json"` — le projet est un projet Rork (app `NovaMeet`, `ios-novameet`, framework `swift`) |
| Identifiant de bundle | `app.rork.vfshalqd7dzrrfyc7qzi1` — espace de nommage Rork |
| Audits des tours précédents | « la chaîne qui a produit le build 34 **est** `rork appstore build` » ; « je n'ai **pas besoin** de reconstruire une chaîne de signature GitHub Actions » |
| Historique App Store Connect | builds 1 → 47 tous déposés par le pipeline Rork (`rork apple asc -- builds list`) |
| Actifs de signature dans le dépôt | **aucun** : `git ls-files` ne contient ni `.p12`, ni `.mobileprovision`, ni certificat, ni clé |

**Conclusion** : le build 38 a été compilé sur les machines de Rork, signé avec l'identité de
signature gérée par Rork (automatic signing), puis téléversé via la connexion App Store Connect
que le propriétaire a autorisée une fois dans **son compte Rork**. Ni le certificat, ni la clé
d'API, ni le profil de provisionnement ne transitent par le dépôt : ils vivent côté Rork et côté
compte Apple.

## 2. Pourquoi ces accès ne peuvent pas être réutilisés depuis ici

| Accès nécessaire | État réel, vérifié |
|---|---|
| CLI Rork (`rork appstore build`) | **absent**. `find / -name '*rork*'` ne renvoie que des fichiers `rork.json` descriptifs ; `/home/user/.rork/bin` figure encore dans le `PATH` mais **le dossier n'existe plus** (reste d'une session précédente) |
| Réinstallation du CLI | impossible par les canaux standards : `@rork/cli`, `rork-cli`, `@rork-ai/cli` → **HTTP 404** sur le registre npm |
| Session Rork | **expirée** : `~/.rork/auth.json` portait `expires_at = 2026-12-16 01:22 UTC` ; aucun jeton dans l'environnement (`env`), aucun dans `/var/tmp` |
| Droit de compiler chez Rork | **plan payant requis** (« Build mode … A paid plan unlocks Build mode ») ; solde **0/100 crédits**. Recharger = dépense, exclu |
| Certificat de distribution Apple | **nulle part** : ni dans le dépôt, ni sur la machine (`find / -iname '*.p12'`, `AuthKey_*` → rien) |
| Clé d'API App Store Connect | **absente du dépôt** : le runner l'a prouvé lui-même, `signature_disponible: false` |

Autrement dit : la mise à jour précédente n'a jamais laissé d'identifiants réutilisables ici, parce
qu'elle n'en utilisait aucun localement. **Il n'y a donc rien à « retrouver » dans le projet** :
la seule chose réutilisable d'un build précédent, un certificat de distribution, ne réside jamais
dans un dépôt Git.

## 3. Ce qui manque, au mot près

Une seule chose, et elle débloque tout le reste :

> **Une clé d'API App Store Connect, rôle App Manager** — soit 3 valeurs (`ASC_KEY_ID`,
> `ASC_ISSUER_ID`) et le contenu du fichier `.p8`.

Avec `-allowProvisioningUpdates` (déjà présent dans le workflow), Xcode **génère lui-même** le
certificat de distribution et le profil : **aucun `.p12`, aucun `.mobileprovision` à fournir.**
`APPLE_TEAM_ID` est déjà connu : `RDJBD672X4`.

Ces quatre éléments sont des secrets du dépôt (Settings → Secrets and variables → Actions). Je ne
peux ni les créer ni les deviner : l'API GitHub me répond 401 et une *deploy key* SSH n'ouvre que
git. C'est la seule barrière, et elle est dans le compte Apple — pas dans le code.

## 4. État du pipeline, prêt à finir

- Runner macOS : **opérationnel** — preuve du 20/12 : `BUILD SUCCEEDED`, **19/19 tests**, 8 min 53 s.
- Archive signée → IPA → `altool --upload-app` (avec repli `destination=upload`) : en place.
- Affectation TestFlight automatique : **neutralisée** conformément à la consigne (aucun groupe
  créé, TestFlight non configuré).
- Soumission App Store : **impossible** dans ce workflow, aucune étape ne la contient.
- Build 38 : jamais approché. `main` : `314d104a8`, intacte. PR #1 : non fusionnée.
- Préflight : **27 PASS / 0 échec**.
