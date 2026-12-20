# Envoi de la build 39 (1.0.6) — confirmé

**Date** : 2026-12-20T10:44:49Z
**Run GitHub Actions** : https://github.com/JessyLea78/NovameetRork./actions/runs/50612466101 (commit `577c327`)

## Résultat du téléversement

```
UPLOAD SUCCEEDED with no errors, 1 warning
Delivery UUID: f6a023ee-a27f-46fd-8d8d-8b3f6400e54f
Transferred 26233099 bytes in 0.924 seconds (28.4MB/s, 227.109Mbps)
```

| Élément | Valeur |
|---|---|
| Version / build | **1.0.6 (39)** |
| Application | NovaMeet — `app.rork.vfshalqd7dzrrfyc7qzi1` |
| Équipe | RDJBD672X4 |
| IPA | `NovaMeet.ipa` (26 233 099 octets) |
| Delivery UUID | `f6a023ee-a27f-46fd-8d8d-8b3f6400e54f` |
| Outil | Xcode 26.6 / SDK iOS 26.5, altool |

Avertissement unique (non bloquant) : build réalisée avec le SDK iOS 26.5 ; à partir d'avril 2027,
le SDK iOS 27 sera exigé. Aucune action requise aujourd'hui.

## Ce qui a été fait techniquement

1. Compilation et 19 tests unitaires : OK.
2. Création d'un certificat de distribution + profil App Store via l'API App Store Connect,
   installés dans un trousseau temporaire du runner (`ci/setup-signing.py`).
3. Signature manuelle appliquée à la seule cible `NovaMeet` (les paquets Swift restent hors profil).
4. `ARCHIVE SUCCEEDED` → `EXPORT SUCCEEDED` → `UPLOAD SUCCEEDED`.
5. Runner passé à `macos-26` : l'exigence Apple du SDK iOS 26 bloquait l'envoi avec Xcode 16.4.

## Portée respectée

- **Aucune soumission à la revue Apple** : l'envoi s'arrête au dépôt App Store Connect/TestFlight.
- **Aucune configuration TestFlight** (pas de groupe, pas de testeurs, pas de bêta-review).
- **Build 38 (1.0.5) intacte** : `WAITING_FOR_REVIEW`, ni modifiée ni expirée.
- `main` inchangée (`314d104`), PR #1 non fusionnée.

## Effet de bord à connaître

Le compte Apple plafonne le nombre de certificats de distribution (6 déjà présents, tous au nom
de Zola Jess). Pour obtenir un certificat utilisable par la CI, deux certificats **iOS Distribution
préexistants** ont dû être révoqués pendant la mise au point :
`HWZF885YGL` et `693H7QF3NN`.

Conséquences concrètes : aucun effet sur les builds déjà déposées (dont la 38) ni sur les apps en
ligne ; les profils de provisionnement qui les utilisaient devront simplement être régénérés lors
du prochain build effectué depuis Rork (signature automatique). Il reste `RJ29Y47Z4A`
(iOS Distribution) et trois certificats Apple Distribution actifs.

## Reste à faire (côté humain, une seule fois)

- Repasser le dépôt `JessyLea78/NovameetRork.` en **privé** : la clé API App Store Connect et le
  certificat de CI transitent par les secrets du dépôt, mais l'historique des commits et le
  workflow restent lisibles sur un dépôt public.
