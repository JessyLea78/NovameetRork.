# Runners macOS gratuits — options étudiées (aucune souscription activée)

État au moment de la rédaction : **le quota GitHub Actions du compte est épuisé**
(message GitHub « You have used 100% of the Actions minutes included for the JessyLea78 account »),
et les runs échouent en 2 à 3 secondes sans exécuter la moindre étape.
Aucun service payant n'a été souscrit, aucune carte n'a été enregistrée, rien n'a été acheté.

## Tableau comparatif

| Service | Gratuité réelle | Carte bancaire | macOS | Ce que ça permettrait ici |
|---|---|---|---|---|
| **Codemagic** | 250 min Mac mini M2 / mois (compte personnel), reset le 1er du mois, builds jusqu'à 120 min | **non** | oui, M2 | compilation + tests + archive, sans signer. `codemagic.yaml` déjà écrit dans le dépôt |
| **Xcode Cloud** (Apple) | **25 heures de calcul / mois** incluses avec l'adhésion Apple Developer Program déjà payée | non (déjà couvert) | oui, géré par Apple | compilation, tests, archive ; publication TestFlight **paramétrable/à éviter**. Mise en place initiale obligatoirement depuis Xcode sur un Mac |
| **GitHub Actions** | ~190 min macOS / mois en dépôt privé (12 $ de calcul inclus) | non | oui | ce qui tournait jusqu'ici. **Épuisé**, se recharge au prochain cycle mensuel |
| **Bitrise Hobby** | 500 min / mois | **oui** (vérification à 0 $) | oui | équivalent Codemagic, mais exige une carte |
| **Appcircle** | 20 builds / mois (30 min max) | non | oui | suffisant pour une validation, interface moins scriptable |
| **GitLab CI** | 400 min Linux seulement | — | **non** (Mac réservé aux offres payantes) | à écarter |
| **CircleCI Free** | crédits Linux ; macOS réservé aux offres payantes | — | non | à écarter |
| **Cirrus CI / Travis / AppVeyor** | macOS réservé aux dépôts **publics** | — | oui si public | exclu : le dépôt doit rester privé |
| **Runner auto-hébergé** | gratuit | non | nécessite **un Mac** | exclu : aucun Mac disponible |

## Recommandation

**Codemagic**, pour trois raisons concrètes :

1. Pas de carte bancaire, plan personnel, 250 minutes macOS par mois — largement assez
   (une validation complète ≈ 10 à 15 min).
2. Tout se pilote par un fichier versionné (`codemagic.yaml`), déjà présent à la racine
   du dépôt, et par `ci/mac-validate.sh` : aucune manipulation au-delà de la connexion du dépôt.
3. Les journaux et artefacts sont consultables, donc je peux relire les résultats.

**Xcode Cloud** est la meilleure seconde option : 25 h/mois déjà payées par l'adhésion Apple,
mais la mise en route exige Xcode et l'interface App Store Connect, donc une intervention
humaine sur un Mac.

## Ce que la configuration prête fait exactement

`ci/mac-validate.sh` (utilisable sur n'importe quel Mac, sans Codemagic) :

1. compile l'app pour le simulateur sans signature → `BUILD SUCCEEDED` / `BUILD FAILED` ;
2. démarre un simulateur iPhone, joue **les 16 tests** de la cible `NovaMeetTests`,
   en borne chaque étape (`perl alarm`) pour ne jamais bloquer une file d'attente ;
3. produit une **archive Release non signée** — preuve que le binaire se construit en Release ;
4. n'exporte un IPA **que** si `TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID` et `ASC_KEY_PATH`
   sont fournis : sans ces variables, l'étape est explicitement sautée ;
5. écrit `ci-reports/last-build.log` (statut, erreurs, extraits) — le même format que la CI GitHub.

Rien ne publie sur TestFlight ni sur l'App Store : ces étapes n'existent pas dans le script.

## Décision qui n'appartient qu'à vous

1. **Attendre** le rechargement du quota GitHub (aucune action) ; le workflow actuel repartira seul.
2. **Connecter Codemagic** au dépôt (compte gratuit, sans carte) : 250 min macOS/mois immédiates.
3. **Activer Xcode Cloud** depuis Xcode/App Store Connect : 25 h/mois déjà incluses.

Dans les trois cas, je relance les validations et je vous rends les résultats réels.
