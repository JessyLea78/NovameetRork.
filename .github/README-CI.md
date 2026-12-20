# Chaîne de compilation iOS sur runner GitHub

Le dépôt ne peut pas être compilé depuis un environnement Linux : SwiftUI, UIKit et le SDK iOS
n'existent que sur macOS. Ce workflow exécute donc la compilation sur un runner **macOS fourni par
GitHub**, sans qu'aucun Mac soit nécessaire.

## Ce qui fonctionne sans aucun secret

L'étape « Compiler pour le simulateur » ne demande aucune signature. Elle révèle **toutes les erreurs
Swift réelles** et dépose le journal `build-simulator.log` en artefact. C'est le premier résultat
attendu : soit la compilation passe, soit on obtient la liste exacte des erreurs à corriger.

## Secrets à ajouter pour l'archive et TestFlight

Dans GitHub → Settings → Secrets and variables → Actions :

| Secret | Contenu |
|---|---|
| `APPLE_TEAM_ID` | identifiant d'équipe Apple (`RDJBD672X4` d'après les enregistrements du projet) |
| `ASC_KEY_ID` | identifiant de la clé API App Store Connect |
| `ASC_ISSUER_ID` | identifiant d'émetteur de cette clé |
| `ASC_API_KEY_P8` | **contenu complet** du fichier `.p8` de la clé API |

Sans ces secrets, le workflow compile quand même : l'archive, l'export et TestFlight sont simplement
ignorés (les étapes sont conditionnées).

## Coût

Runner macOS sur dépôt privé : les minutes macOS sont décomptées ×10 sur le quota inclus du plan
GitHub (≈ 200 minutes macOS par mois offertes avec 2 000 minutes incluses). Une compilation complète
consomme typiquement quelques minutes. **Aucun paiement n'est déclenché** tant que le quota inclus
n'est pas dépassé ; si vous préférez une garantie absolue, indiquez-le et je désactive le workflow.
