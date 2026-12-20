# Risques restants avant soumission — 1.0.6 (build 39)

État : branche `coordination/arena-handoff`, commit de référence en fin de fichier.
Aucune publication, aucune migration appliquée, aucune dépense.

## Ce qui est réellement validé

| Validation | Preuve |
|---|---|
| Compilation de la cible application | rapport CI `c0e3576` (commit `9a6c3b4`) : `** BUILD SUCCEEDED **` |
| Syntaxe Swift de tout le projet | `swiftc -parse` sur **128 fichiers** → 0 erreur |
| Logique métier (18 tests) | `swift test` → **18 tests réussis** (réponses de story, badges, miniatures, recherche d'invitation, robustesse serveur) |
| Migration 46 (réponses) | banc PostgreSQL local → **13/13 PASS** |
| Migration 47 (invitation par profil) | banc PostgreSQL local → **20/20 PASS**, rollback compris |
| Migration 45 (retrait AAL2) | 4 fonctions + 2 politiques, rollback symétrique |
| Conformité App Store statique | `ci/preflight.sh` → **18 PASS / 0 ECHEC** |
| Version / build | 1.0.6 (39), supérieurs à 1.0.5 (38) |

## Ce qui n'est pas validé

| Élément | Raison | Impact |
|---|---|---|
| Les 19 tests dans Xcode et sur simulateur | aucun runner macOS disponible (quota GitHub épuisé, pas de Mac, crédits Rork 0/100) | les tests de vues ne sont pas exercés |
| Archive `.xcarchive` et IPA | idem : `xcodebuild` exige macOS | **aucun binaire prêt à envoyer** |
| Signature et provisioning | jamais sollicités | présence des secrets Apple inconnue |
| Rendu visuel des nouveaux écrans | jamais exécuté | assumé : code défensif, aucune API exotique |

## Risques classés

### 1. Bloquant — aucune archive ni IPA produite
Cet environnement est Linux. Sans macOS, il n'y a pas de `xcodebuild`. Le quota GitHub
est épuisé (run `39bd8a9` : 3 s, aucune étape). **Un binaire ne peut pas être produit ici.**
Trois voies, toutes gratuites : attente du quota GitHub ; connexion de Codemagic
(`codemagic.yaml` prêt, 250 min macOS/mois, sans carte) ; Xcode Cloud (25 h/mois déjà incluses).
Le script `ci/mac-validate.sh` produit ensuite archive + IPA en une commande.

### 2. Élevé — version 1.0.5 (build 38) toujours en revue
Soumettre 1.0.6 pendant que 1.0.5 attend une décision la remplace. Décision produit,
laissée à votre arbitrage. **Rien n'a été modifié de ce côté : build 38 intact.**

### 3. Moyen — fonctionnalités dépendant de migrations non appliquées
Les réponses aux stories (migration 46) et l'invitation par profil (migration 47) ne
fonctionnent pas en production tant que les migrations ne sont pas appliquées.
Mitigation livrée : détection de l'objet serveur manquant et **masquage immédiat** de la
commande (aucune erreur visible, aucune boucle). Testé par 3 tests dédiés.

### 4. Moyen — numéro de build selon l'outil de production
Le projet Xcode déclare désormais 1.0.6 / 39. Si la build est produite par Rork et non par
Xcode, vérifier que Rork utilise ces valeurs (sinon saisir 1.0.6 et 39 dans son interface),
faute de quoi Apple refusera l'envoi (« build number must be higher than 38 »).

### 5. Faible — migration 47 modifie une fonction existante
`owner_founder_invitations()` est recréée avec deux colonnes de plus. Un client de l'admin
déjà installé continue de fonctionner (colonnes supplémentaires ignorées), et le rollback
restaure la signature d'origine — vérifié par le banc (6 contrôles après rollback).

### 6. Faible — manifeste de confidentialité
Ajout de `NSPrivacyAccessedAPICategoryFileTimestamp` (raison `C617.1`) pour le cache de
miniatures. Sans cette déclaration, Apple envoie un avertissement ITMS-91053 sans bloquer.
Manifeste validé (`plistlib`), suivi publicitaire désactivé.

## Garde-fous vérifiés avant tout envoi
`main` = `314d104a80c8`, intacte · PR #1 non fusionnée · build 38 non touché ·
aucune migration appliquée à Supabase · aucune dépense · aucune publication.
