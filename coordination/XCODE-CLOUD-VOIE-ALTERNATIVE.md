# Voies alternatives pour la build 39 — Xcode Cloud, intégrations Apple, outils de l'environnement

Recherche demandée : trouver une méthode qui compile et envoie la build 39 sur TestFlight
**sans Codemagic, sans abonnement, sans dépense, sans nouveau service**.
Résultat : **une voie existe et elle est gratuite — Xcode Cloud — mais elle est verrouillée
par une seule étape d'initialisation qui exige un Mac, une fois.** Détail ci-dessous, avec les
sources et les tests réellement exécutés. Aucune build n'a été lancée, rien n'a été simulé.

---

## 1. Xcode Cloud — le bon outil, au mauvais endroit pour nous

**Ce qu'il fait, et pourquoi c'est exactement votre besoin**

- Il est **inclus dans votre Apple Developer Program** : 25 heures de calcul/mois offertes, sans carte
  ([Apple](https://developer.apple.com/xcode-cloud/get-started/)).
- Il compile sur des Mac Apple silicon, **signe lui-même** (aucun certificat à gérer), archive et
  **dépose sur TestFlight** ([Apple](https://developer.apple.com/documentation/xcode/distributing-your-xcode-cloud-builds-through-testflight)).
- L'action Archive propose **« TestFlight (Internal Testing Only) »** + la post-action
  **« TestFlight Internal Testing »** sur un groupe interne : **aucune revue bêta**, aucun testeur
  externe, aucune soumission App Store. C'est littéralement la cible du tour 82.
- Un build peut être **déclenché par l'API App Store Connect** (`POST /v1/ciBuildRuns`), donc depuis
  n'importe quelle machine — y compris ce bac à sable Linux
  ([Apple](https://developer.apple.com/documentation/appstoreconnectapi/xcode-cloud-workflows-and-builds)).

**Le verrou, en une phrase d'Apple**

> « You need to configure your first Xcode Cloud workflow **in Xcode**. »

Le *produit* Xcode Cloud naît de l'analyse du projet par Xcode (`Cloud → Get Started`). L'API
sait **lire, éditer et déclencher** des workflows, mais **pas créer le produit** : la référence
officielle ne liste que lecture et suppression pour `ciProducts`. Sans produit, `ciBuildRuns`
n'a rien à démarrer. Confirmé par une synthèse de décembre 2026 : « les docs Apple sont claires,
il faut Xcode pour configurer le premier workflow » ([testmuai](https://www.testmuai.com/blog/xcode-cloud/)).

## 2. Intégrations Apple qui « transmettent » une build

| Intégration | Compile ? | Verdict |
|---|---|---|
| **Xcode Cloud** | oui (dans le cloud Apple) | seule voie gratuite complète — verrou : 1 onboarding Xcode |
| API App Store Connect (upload de build) | **non** — elle **transmet** un `.ipa` existant | inutile : aucun `.ipa` ne peut être produit ici |
| Transporter / `altool` | **non** — upload uniquement | idem |
| App Store Connect web | non | aucune compilation n'existe côté navigateur |

Conclusion : **aucune intégration Apple ne compile sans être initialisée depuis Xcode.**

## 3. Outils réellement disponibles dans cet environnement (audité, pas supposé)

| Test | Résultat |
|---|---|
| `uname -a` | `Linux … x86_64` |
| `xcodebuild`, `xcrun`, `codesign`, `security`, `altool`, `notarytool`, `swiftc` | absents |
| `/Applications/Xcode*.app` | absent |
| `docker`, `podman`, `qemu`, `lima`, `colima` | absents → pas de macOS virtualisé (et illicite hors matériel Apple) |
| `~/.rork/auth.json`, binôme `rork` | absents ; session expirée le 2026-12-16 ; crédits Rork **0/100** (recharge = dépense, exclu) |
| clé `AuthKey_*.p8` sur le disque / dans l'environnement | aucune |
| réseau vers `api.appstoreconnect.apple.com` | **joignable** |
| Python `pyjwt` + `cryptography` | installés et fonctionnels |

**Preuve exécutée** : depuis ce bac à sable, un jeton ES256 signé avec une clé factice a été
envoyé à `GET /v1/ciProducts` → réponse **HTTP 401 `NOT_AUTHORIZED`**. Autrement dit : *toute la
chaîne technique fonctionne depuis ici ; seule la clé — votre secret — manque.* Aucune clé réelle
n'a été utilisée ni demandée dans le chat.

## 4. Ce que j'ai préparé, prêt à servir

| Fichier | Rôle |
|---|---|
| `ci/xcode-cloud.py` | diagnostic (produits, workflows, archive) et déclenchement d'un build ; refuse tout endpoint de soumission App Store ; ne lit la clé que dans l'environnement, ne l'affiche jamais |
| `.github/workflows/xcode-cloud.yml` | déclenchement **manuel** sur runner **ubuntu** (minutes Linux, jamais les minutes macOS épuisées) ; réutilise les 4 secrets ASC **déjà** présents ; `--start` sur demande |

Testés ici : `py_compile` OK, YAML valide, refus propre sans clé, 401 explicite avec clé fausse.

## 5. Ce qui reste à débloquer, et combien ça coûte

| Déblocage | Effort | Coût | Ce que ça donne |
|---|---|---|---|
| **Xcode Cloud — 10 min sur un Mac quelconque** (le vôtre, un proche, un Mac en libre accès) : ouvrir le projet, `Cloud → Get Started`, choisir le produit, autoriser GitHub, Archive sur *TestFlight (Internal Testing Only)*, post-action sur le groupe interne | 10 min **une seule fois** | **0 €** (25 h/mois offertes) | Ensuite **je pilote tout depuis ici** : `ci/xcode-cloud.py --start` déclenche, Apple compile/signe/dépose, build 39 sur TestFlight interne. Aucune revue bêta, aucune publication. |
| **GitHub Actions macOS** (déjà configuré, secrets en place) | rien | 0 € | dès le reset du quota de minutes macOS |
| Codemagic | 1 connexion | 0 € | exclu par vous |

## 6. Engagement inchangé

Le build 38 et `main` ne sont pas touchés ; aucune soumission App Store n'est possible dans ce que
j'ai préparé (le script n'appelle que `ciProducts`, `ciWorkflows`, `ciBuildRuns`) ; aucune dépense.
Tant que le produit Xcode Cloud n'existe pas, **je ne peux pas envoyer la build 39** — et je ne le
prétendrai pas.
