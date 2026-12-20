# Run macOS du 2026-12-20 — résultats réels

Lien : https://github.com/JessyLea78/NovameetRork./actions/runs/50582742426
Commit construit : `4a60002` · branche `coordination/arena-handoff`
Runner : `macos-15` (fourni par GitHub, public → non décompté) · 04:49:57 → 04:58:50 = **8 min 53 s**

## Ce qui a été exécuté, étape par étape

| # | Étape | Résultat |
|---|---|---|
| 1-3 | mise en place, checkout, marqueur | ✅ |
| 4 | Environnement Xcode | ✅ **Xcode 16.4**, SDK iPhoneSimulator18.5 |
| 5 | Schémas disponibles | ✅ |
| 6 | Contrôles de pré-soumission | ✅ **27 PASS / 0 échec** |
| 7 | Résolution Swift Package | ✅ |
| 8 | **Compilation (simulateur)** | ✅ **BUILD SUCCEEDED** (7 274 lignes de journal) |
| 9 | **Tests unitaires** | ✅ **19/19 — « Test run with 19 tests passed » en 0,864 s**, `** TEST SUCCEEDED **` |
| 10 | Journaux en artefact | ✅ |
| 11 | Écrire la clé API App Store Connect | ⛔ **SANS OBJET — secret absent** |
| 12 | Archiver (Release, signé) | ⛔ **non tenté** |
| 13 | Exporter l'IPA | ⛔ **non tenté** |
| 14 | Envoyer sur TestFlight | ⛔ **non tenté** |
| 15 | Affecter au groupe interne | ⛔ **non tenté** |
| 16 | Rapport poussé dans la branche | ✅ |

Rapport auto-produit par le runner (`ci-reports/last-build.log`) :

    statut_compilation: BUILD SUCCEEDED
    lignes_journal_compilation:     7625
    signature_disponible: false
    archive: non tentee
    ipa:
    envoi_testflight: non effectue ou en echec

## Le point bloquant, désormais certain

Le job n'est plus refusé par GitHub : le précédent blocage était bien le message d'annotation
« The job was not started because recent account payments have failed or your spending limit
needs to be increased », que la visibilité publique a supprimé. Le runner a tourné 8 min 53 s.

Le seul motif qui reste est `HAS_SIGNING = ${{ secrets.ASC_KEY_ID != '' }}` → **faux**. Autrement
dit : **le dépôt ne contient aucun identifiant App Store Connect**. Les étapes 11 à 15 sont
conditionnées par ce drapeau, d'où leur saut — ce n'est pas une erreur de code, c'est une
absence de clé.

Quatre secrets sont attendus, exactement sous ces noms :

| Secret | Contenu |
|---|---|
| `ASC_KEY_ID` | Key ID de la clé API App Store Connect |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_API_KEY_P8` | contenu du fichier `AuthKey_XXXX.p8` |
| `APPLE_TEAM_ID` | `RDJBD672X4` |

Ils ne peuvent pas être créés par un tiers : la clé privée n'existe que dans le compte Apple du
propriétaire. Je n'ai par ailleurs aucun droit d'administration sur le dépôt (une *deploy key*
SSH ne donne accès qu'à git ; l'API GitHub me répond 401).

## Ce qui n'a pas été touché

Build 38 (1.0.5) : intacte, toujours en revue. PR #1 : non fusionnée. Aucune soumission App Store,
aucune revue Apple, aucune version créée. `main` : `314d104a8`, inchangée.
