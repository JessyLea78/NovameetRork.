# NovaMeet 1.0.6 (build 39) → TestFlight — manipulations à effectuer

Vérification du workflow `ios-testflight` faite. Il est corrigé. Rien ne se déclenche
tout seul : aucun build, aucun envoi avant votre clic.

## Le point vérifié : `submit_to_testflight: false` n'empêche pas la distribution interne

Ce ne sont pas deux options du même réglage, mais deux actions distinctes :

| Option | Ce qu'elle fait réellement |
|---|---|
| `submit_to_testflight` | Soumet la build à la **revue bêta d'Apple**, exigée uniquement pour les testeurs **externes**. Documentation officielle de l'outil : `--testflight` = « submission … for Testflight beta app review **to allow external testing** » |
| `beta_groups` | Ajoute la build au **groupe de testeurs** nommé (interne ou externe), sans revue |

Donc : `submit_to_testflight: false` **+** `beta_groups` = dépôt de la build et distribution
aux **testeurs internes**, sans aucune revue bêta. C'est exactement ce que vous demandez.

## Corrections apportées au workflow

1. `submit_to_app_store: false` désormais **écrit explicitement** (et vérifié par un test).
2. Aucune revue bêta externe : `submit_to_testflight: false` conservé et justifié en commentaire.
3. `beta_groups` documenté dans le fichier, prêt à activer avec le nom exact de votre groupe.
4. Interdiction explicite d'ajouter `expire_build_submitted_for_review` : cette option
   expirerait les builds en revue — donc potentiellement la 1.0.5 (build 38).
5. **Aucun déclenchement automatique** : les deux workflows sont manuels (le déclenchement
   sur push a été retiré). Rien ne consomme de minutes ni n'envoie quoi que ce soit sans un clic.
6. Étape d'export simplifiée (`xcode-project use-profiles` standard) : moins de risque d'échec
   à la génération de l'IPA ; aucune option exotique.
7. Garde-fou de branche rendu compatible avec le HEAD détaché de Codemagic (sinon le préflight
   aurait fait échouer le build pour une mauvaise raison).

`ci/preflight.sh` : **27 contrôles, 0 échec**.

---

# A. Apple — 5 étapes (une seule fois, ≈ 3 min)

1. Ouvrir **appstoreconnect.apple.com** → **Users and Access** → onglet **Integrations**
   → **App Store Connect API** → bouton **+**.
2. Nom de la clé : `Codemagic`. Rôle : **App Manager**. Cliquer **Generate**.
3. Relever et noter :
   - le **Key ID** (colonne de la ligne créée),
   - l'**Issuer ID** (affiché au-dessus du tableau).
4. Cliquer **Download API Key** → un fichier `.p8` est téléchargé **une seule fois**.
   Le garder sur l'ordinateur, ne pas l'envoyer par message.
5. Aller dans votre app → **TestFlight** → **Testeurs internes** → noter le **nom exact**
   du groupe (par exemple « Interne », « NovaMeet Team »…).

# B. Codemagic — 5 étapes (une seule fois, ≈ 4 min)

1. **codemagic.io** → **Sign up with GitHub** (offre gratuite, aucune carte bancaire).
2. Autoriser Codemagic à accéder au dépôt privé **JessyLea78/NovameetRork.**
3. **Settings → Integrations → Developer Portal → Connect**, puis :
   - *App Store Connect API key name* : **`novameet_asc`** (ne pas changer, ce nom est dans le fichier) ;
   - *Issuer ID* : valeur de A.3 ;
   - *Key ID* : valeur de A.3 ;
   - *API key* : le fichier `.p8` de A.4.
4. **Apps → Add application** → choisir le dépôt (le fichier `codemagic.yaml` est détecté seul)
   → vérifier que la branche est **`coordination/arena-handoff`**.
5. Onglet **Notifications** de l'app : laisser l'e-mail activé (c'est ainsi que je lirai le résultat).

# C. Lancer — un clic, après votre accord

**Start new build** → workflow **`ios-testflight`** → **Start**.

Le workflow enchaîne seul : contrôles → 19 tests sur simulateur → signature →
archive Release + IPA → **dépôt sur App Store Connect**. Aucune soumission App Store.

# D. Rendre la build visible pour vos testeurs internes

- **Sans rien modifier** : App Store Connect → app → **TestFlight** → **Testeurs internes**
  → **+** → choisir la build **39** → *Ajouter*. Deux clics, après traitement par Apple
  (5 à 30 min).
- **Sans aucun clic** : avant de lancer, décommenter dans `codemagic.yaml`
  ```yaml
        beta_groups:
          - <nom exact relevé en A.5>
  ```
  puis lancer : la build est affectée au groupe automatiquement.

# Garanties vérifiées

Aucune publication App Store · aucune revue bêta externe · la 1.0.5 et le build 38 ne sont
ni remplacés ni retirés · aucune dépense (plan gratuit sans carte) · aucun merge · `main` intacte.
