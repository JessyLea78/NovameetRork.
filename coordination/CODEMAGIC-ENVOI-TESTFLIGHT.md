# Envoi de la 1.0.6 (build 39) sur TestFlight via Codemagic

Tout est prêt côté dépôt. Il reste **deux préparations dans vos comptes** (une seule fois),
puis **un clic** pour lancer.

Rien à coller dans ce chat. Aucune clé, aucun mot de passe ne transite ici.

---

## A. Apple — créer la clé API (≈ 3 minutes)

1. Aller sur [appstoreconnect.apple.com](https://appstoreconnect.apple.com) → **Users and Access**
   → onglet **Integrations** → **App Store Connect API** → bouton **+**.
2. Nom : `Codemagic`. Rôle d'accès : **App Manager** (c'est le niveau exigé pour envoyer une build).
3. Cliquer **Generate**. Noter les deux valeurs affichées :
   - **Key ID** (colonne de la clé créée),
   - **Issuer ID** (au-dessus du tableau des clés).
4. Cliquer **Download API Key** et conserver le fichier `.p8` : **il ne peut être téléchargé
   qu'une seule fois**. Il sera déposé dans Codemagic, jamais ici.
5. Vérifier le nom du groupe de testeurs internes : App Store Connect → votre app →
   **TestFlight** → **Testeurs internes**. Retenir le nom exact (souvent « Interne »).

## B. Codemagic — connecter le dépôt et la clé (≈ 4 minutes)

1. [codemagic.io](https://codemagic.io) → **Sign up with GitHub**. Offre **gratuite, sans carte
   bancaire** : 250 minutes macOS par mois, rechargées le 1ᵉʳ de chaque mois, compte personnel.
2. Autoriser l'accès au dépôt privé **JessyLea78/NovameetRork.** (installation GitHub App).
3. **Settings → Integrations → Developer Portal → Connect**, puis renseigner :
   - *App Store Connect API key name* : **`novameet_asc`** ← ce nom est déjà celui écrit
     dans `codemagic.yaml`, ne pas le changer ;
   - *Issuer ID* et *Key ID* : les valeurs de l'étape A ;
   - *API key* : le fichier `.p8` téléchargé.
4. **Apps → Add application** → choisir le dépôt → la configuration est détectée
   automatiquement (`codemagic.yaml` présent à la racine).
5. Dans les réglages de l'app, vérifier : branche = **`coordination/arena-handoff`**.
6. Onglet **Notifications** de l'app : laisser l'e-mail activé (c'est par là que j'aurai
   le résultat du build, sans accès à vos comptes).

## C. Lancer l'envoi — un seul clic

Dans Codemagic : **Start new build** → workflow **`ios-testflight`** → **Start**.

Ce workflow enchaîne, sans aucune intervention :

1. `ci/preflight.sh` — 20 contrôles de pré-soumission ;
2. les **19 tests unitaires** sur simulateur (bornés : simulateur pré-démarré, alarme autour
   de `xcodebuild`) ;
3. préparation de la signature puis **`xcode-project build-ipa`** — archive Release + IPA
   avec l'option `testFlightInternalTestingOnly` (distribution interne, **sans revue bêta**) ;
4. **envoi vers App Store Connect** via l'intégration `novameet_asc`.

Ce workflow **ne contient aucune clé de soumission App Store** (`submit_to_app_store` absent,
`submit_to_testflight: false`). Il dépose la build ; il ne la soumet à personne.

## D. Rendre la build visible pour vos testeurs internes

Deux cas :

- **Automatique** : si le nom du groupe interne est connu, décommenter dans `codemagic.yaml`
  ```yaml
        beta_groups:
          - Interne
  ```
  (avec le nom exact relevé à l'étape A.5) puis relancer. La build est affectée au groupe.
- **Manuel (2 clics)** : App Store Connect → app → **TestFlight** → **Testeurs internes** →
  **+** → sélectionner la build 39 → *Ajouter*. Les testeurs reçoivent la notification.

Le premier traitement par Apple prend 5 à 30 minutes. La question sur le chiffrement ne sera
pas posée : le manifeste déclare `ITSAppUsesNonExemptEncryption = NO`.

## E. Ce que je fais dès que c'est lancé

Je lis les notifications e-mail du build et d'Apple, puis je vérifie et vous rends :
le statut de compilation, le résultat des 19 tests, la présence de l'IPA, l'accusé d'envoi,
puis le statut de traitement Apple de la build 39 et son affectation au groupe interne.

## Garanties

- La **1.0.5 (build 38)** reste en revue, intacte : aucun envoi sur la version App Store.
- **Aucune soumission App Store**, aucun `submit_to_app_store` dans la configuration.
- **Aucune dépense** : plan gratuit, sans carte. Si les 250 minutes mensuelles étaient épuisées,
  Codemagic s'arrête au lieu de facturer.
- **Aucun merge**, **aucun changement de `main`**, aucune migration Supabase.
