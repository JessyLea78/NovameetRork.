# Synchroniser et publier NovaMeet Web via Rork

## État au 28 novembre 2026

Le commit `18dbd1b` est présent sur `origin/arena/build-48-founder-invitations`; le checkout local suit la même branche. L’hôte `novameet-j8czgwt.rork.app` sert encore une version antérieure : `/r/founder_2` retourne 404, `/i/` termine en 404, l’AASA ne déclare pas `/r/*`, et l’accueil dit encore « bientôt sur l’App Store ». Le build Web local, lui, contient les routes corrigées et la page App Store. Aucun accès au panneau du projet Rork n’est fourni dans cette session; aucune publication n’a été faite. L’étape GitHub (commit sur la branche) est terminée; il reste la liaison/synchronisation dans Rork et la publication Web.

## Voie concrète, sans changer d’hébergement ni de domaine

1. Pousser le commit de réparation sur la branche existante `arena/build-48-founder-invitations` du dépôt `JessyLea78/NovameetRork..` (ne pas utiliser `main` ni `coordination/arena-handoff`). Le push de code n’est pas une publication Rork.
2. Dans Rork, ouvrir le projet qui possède exactement l’URL `novameet-j8czgwt.rork.app` et vérifier que c’est bien le projet Web NovaMeet.
3. Dans **⋯ → GitHub → Connect**, connecter/importer le dépôt ci-dessus et sélectionner `arena/build-48-founder-invitations`. Si le projet est déjà lié à GitHub, vérifier que le dépôt et la branche affichés sont bien ceux-ci, puis synchroniser le dernier commit.
4. Ouvrir l’aperçu Rork et vérifier les URL suivantes avant publication :
   - `/r/founder_2` : page de parrainage, pas de 404;
   - `/i/` : page d’invitation incomplète, pas de 404;
   - `/i/ABCD2345` : page du code fondateur;
   - `/` : bouton App Store vers `https://apps.apple.com/app/id6832345986`;
   - `/.well-known/apple-app-site-association` : réponse JSON, appID `RDJBD672X4.app.rork.vfshalqd7dzrrfyc7qzi1`, composants `/r/*`, `/i/*`, `/p/*`, `/auth/callback`.
5. Dans Rork, choisir **Publish → Publish to web** ou **Publish latest version** pour le projet confirmé. Attendre la fin de la publication et noter le commit/version effectivement servi.
6. Refaire les vérifications HTTP externes après publication. GitHub Sync ou le succès du build local ne prouve pas à lui seul que la version publique a changé.
7. Tester les Universal Links sur un vrai iPhone, application installée/signée avec les entitlements correspondants. L’AASA est mise en cache par iOS; un 200 HTTP seul ne prouve pas que le téléphone lance l’application.

## Garde-fous

- Ne pas publier avant d’avoir identifié le projet propriétaire du domaine et vérifié son aperçu.
- Ne pas déployer un Worker Cloudflare vers ce domaine : aucun lien entre ce Worker et le domaine Rork n’est établi.
- Ne pas substituer le domaine GitHub Pages : son AASA racine ne sert pas l’association nécessaire.
- Aucune publication App Store/TestFlight n’est nécessaire pour publier le Web.
- Si le projet Rork n’autorise pas de connecter une branche GitHub, l’alternative est de faire importer/synchroniser le commit final par le propriétaire du projet dans Rork, puis de publier depuis son panneau. Sans accès à ce panneau, cet agent ne peut pas effectuer ni confirmer cette étape.
