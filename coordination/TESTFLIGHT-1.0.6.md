# NovaMeet 1.0.6 (build 39) → TestFlight

Objectif : installer et tester la 1.0.6 depuis TestFlight, **sans** toucher à l'App Store
ni à la 1.0.5 (build 38) en attente de revue.

## Statut réel au moment d'écrire

| Élément | État |
|---|---|
| Code de la 1.0.6 | prêt sur `coordination/arena-handoff` |
| Version / build | 1.0.6 (39) |
| Archive `.xcarchive` | **non produite** |
| IPA | **non produite** |
| Envoi App Store Connect | **non effectué** |
| Build 39 sur TestFlight | **absente** |
| 1.0.5 (build 38) | **intacte**, toujours en revue |
| Soumission App Store de la 1.0.6 | **aucune, et impossible par construction** |

Raison, sans détour : cet environnement est Linux, `xcodebuild` n'y existe pas, et le quota
GitHub Actions est épuisé (dernier run : 3 secondes, aucune étape). Aucune archive ne peut
être fabriquée ici. Les clés App Store Connect du dépôt ne me sont pas lisibles non plus :
je ne peux donc pas téléverser moi-même, même avec une IPA.

## Ce qui est prêt pour que l'envoi soit immédiat

1. **`ci/upload-testflight.sh`** — sur n'importe quel Mac : archive Release signée → IPA
   (`method = app-store-connect`) → `altool --upload-app`. Une commande, trois variables
   d'environnement. Aucune option de soumission à la revue n'y figure.
2. **Workflow GitHub** — les étapes archive/export/envoi utilisent désormais la clé API
   (`-authenticationKey*`) et l'envoi ne dépend plus d'un déclenchement manuel :
   un simple push sur la branche envoie vers TestFlight **si** les secrets sont présents.
   Le rapport publié dans la branche contiendra `ipa:` et `envoi_testflight: OK`.
3. **`codemagic.yaml`** — workflow de validation actif ; bloc TestFlight documenté et
   désactivé (à activer après création de l'intégration App Store Connect dans Codemagic).
4. **Garde-fous vérifiés** — `ci/preflight.sh` : 20 PASS / 0 échec, dont
   « aucune soumission App Store dans la CI » et « script d'envoi limité à TestFlight ».

## Ce qui reste à faire, et par qui

Le strict minimum, une seule fois :

1. **Secrets App Store Connect** dans le dépôt (Settings → Secrets → Actions) :
   `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID = RDJBD672X4`.
   Je ne peux ni les lire ni les créer ; s'ils existent déjà, rien à faire.
2. **Faire tourner une machine macOS** :
   - soit attendre le rechargement du quota GitHub Actions (le push suivant enverra seul) ;
   - soit connecter le dépôt à Codemagic (gratuit, sans carte) et lancer le workflow.
3. **Après traitement par Apple (5 à 30 min)** : App Store Connect → TestFlight →
   groupe « Interne » → sélectionner la build 39 → Ajouter. Les testeurs internes la reçoivent
   alors par notification. (Cocher « What to Test » et répondre à la question sur le chiffrement
   si Apple la pose — le manifeste déclare déjà `ITSAppUsesNonExemptEncryption = NO`.)

## Ce qui ne se produira pas

- Aucune version App Store créée, aucune soumission à la revue.
- La 1.0.5 et son build 38 ne sont pas modifiés.
- Aucune dépense : les deux voies (quota GitHub, Codemagic) sont gratuites.
