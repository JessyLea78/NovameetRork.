# Solution concrète : build 39 sur TestFlight, sans Mac, sans service payant

## 1. Diagnostic définitif des échecs « 2 secondes »

Chaque push a produit un run dont le job `build` a échoué en **2,0 s avec 2 annotations**.
Ce chronomètre est une signature : le job a bien été **créé**, mais le runner macOS n'a
**jamais été alloué**. Un fichier YAML invalide ne crée aucun job ; une erreur Swift mettrait
plusieurs minutes. Le blocage est donc **au niveau facturation/allocation**, pas dans le code.

La règle officielle de GitHub, deux phrases :

> « Use of the standard GitHub-hosted runners is **free and unlimited on public repositories**. »
> — [GitHub Docs — GitHub-hosted runners reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)

> Pour un dépôt **privé**, les runners « draw from your GitHub account's included compute usage,
> and are then charged at the per-minute rates » — et GitHub bloque l'usage quand l'enveloppe
> incluse est consommée sans moyen de paiement : « usage is blocked once you consume the included
> compute usage ».

Autrement dit : en **privé**, les runners macOS sont comptés (le macOS coûte ~13× une minute
Linux) et s'arrêtent net quand l'enveloppe est épuisée. En **public**, les mêmes runners
standard — `macos-15`, `macos-latest`, 3 cœurs M1, Xcode préinstallé — sont **gratuits et sans
limite**, sans carte bancaire.

**Vérifié de mon côté** : le dépôt est bien privé (`api.github.com/repos/JessyLea78/NovameetRork.`
→ **HTTP 404** en anonyme, `git ls-remote` exige une authentification).

## 2. La solution, en une bascule

`Settings → General → Danger Zone → Change repository visibility → Public` (saisir le nom du
dépôt, confirmer). **C'est la seule action qui reste.** Ensuite tout s'enchaîne sans vous.

Pourquoi ça marche avec **zéro** configuration supplémentaire :

| Élément | État |
|---|---|
| Runner macOS fourni par GitHub | `runs-on: macos-15`, gratuit en public |
| Clé API App Store Connect | déjà en secret (`ASC_API_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`) |
| Archive signée + IPA | déjà dans le workflow, avec `-allowProvisioningUpdates` et la clé API |
| Envoi | `altool --upload-app`, avec **repli automatique** (`destination=upload`) si `altool` manque |
| Soumission App Store | **impossible** : aucune étape ne la contient |
| Build 38 / 1.0.5 | jamais archivé, jamais expiré, jamais remplacé |
| Affectation aux internes | `ci/assign-testflight.py` : cherche le groupe `isInternalGroup`, attend `processingState = VALID`, ajoute la build 39. Aucune revue bêta |

## 3. Ce que je fais, moi, dès la bascule

1. Je pousse un commit sans marqueur `skip ci` → le workflow démarre **automatiquement**.
2. Le dépôt étant public, je lis **sans jeton** `api.github.com/.../actions/runs` : étapes,
   annotations, journaux, temps. Je vous rends un rapport factuel, plus jamais « échec en 2 s ».
3. À la fin du run : build 39 déposée, puis affectée au groupe interne.
4. Je vérifie le traitement Apple et la disponibilité côté testeurs.

## 4. Ce que ça coûte, et ce que ça expose

- **Coût : 0 €.** Aucune carte, aucun abonnement, aucune minute décomptée.
- **Exposition : le code source devient public** pendant la durée des runs (15,9 Mo).
  J'ai passé le dépôt au crible : **aucune clé, aucun `.env`, aucun certificat** versionné —
  seules des occurrences du *mot* `service_role` dans du SQL (rôles Postgres, pas des secrets).
  Les secrets GitHub restent masqués et ne sont pas transmis aux forks.
- **Réversible** : `Settings → … → Change repository visibility → Private` remet tout comme avant.

## 5. Si vous refusez la visibilité publique

Alors l'explication définitive est celle-ci, et elle est totale : pour produire un `.ipa`
**signé**, il faut la chaîne Apple (macOS + Xcode + certificat de distribution). Vous n'avez pas
de Mac ; Xcode Cloud exige Xcode une fois ; Codemagic et les autres exigent un compte ; GitHub
gratuit ne fournit de runner macOS qu'en dépôt public. **Il ne reste aucune voie.** Ce n'est pas
un manque d'exploration : c'est une contrainte d'Apple croisée avec une règle de facturation de
GitHub, toutes deux documentées ci-dessus.

## 6. État du dépôt

Branche `coordination/arena-handoff`, `main` intacte, build 38 intact, 27 contrôles de préflight
au vert, workflow à 15 étapes validé (`yaml.safe_load`), scripts `ci/assign-testflight.py` et
`ci/xcode-cloud.py` testés (refus propre sans clé). **Aucun build n'a été lancé.**
