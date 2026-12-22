# NovaMeet — prérequis et contrôle de publication des liens publics

**Statut : préparé uniquement — aucune publication, modification DNS/AASA ou action Rork/GitHub n’a été lancée.**

## Contrôle initial (déjà observé)

- Hôte des liens de l’app : `novameet-j8czgwt.rork.app` (`Supa.webHost`).
- GET `https://novameet-j8czgwt.rork.app/.well-known/apple-app-site-association` : 200, appID `RDJBD672X4.app.rork.vfshalqd7dzrrfyc7qzi1`, mais `/r/*` absent.
- GET `https://novameet-j8czgwt.rork.app/r/founder_2` : 404.
- Les en-têtes de l’hôte indiquent `x-rork-route-source: kv` et `x-rork-target-kind: r2`; la réponse publiée est servie par l’hébergement Rork et ne reflète pas automatiquement le checkout Git local.
- Le checkout contient la route TanStack `/r/$code`, la route AASA qui garde `/i/*` et ajoute `/r/*`, ainsi que le fichier AASA statique sous `web-share/root-site`. Aucun workflow de publication web n’a été trouvé; le `wrangler.jsonc` décrit un Worker local, mais ne lie pas ce Worker au domaine Rork observé.
- `https://jessylea78.github.io/.well-known/apple-app-site-association` et le chemin AASA sous `/novameet-site/` répondent 404; ne pas compter sur ce domaine pour Universal Links tant qu’un AASA racine valide n’est pas servi.

## Plan après approbation explicite

1. Depuis le projet Rork qui possède `novameet-j8czgwt.rork.app`, publier la source web revue (notamment la route `/r/$code` et le handler AASA). Le détenteur du projet doit confirmer le mécanisme Rork de publication et que ce checkout est bien la source voulue; aucune API/autorisation Rork n’est disponible dans cette session.
2. Garder le même appID et les chemins `/i/*`, `/p/*`, `/auth/callback`; ajouter `/r/*`. Ne pas remplacer l’AASA par le seul fichier GitHub Pages sous-chemin.
3. Après publication, vérifier sans authentification :
   - GET `/r/founder_2` renvoie 200, et la page affiche/encode `https://novameet-j8czgwt.rork.app/r/founder_2`;
   - GET `/.well-known/apple-app-site-association` renvoie 200 `application/json`, appID exact, `/i/*` **et** `/r/*` présents;
   - vérifier absence de redirection HTML/erreur sur le fichier AASA.
4. Sur iPhone réel, app installée et signée avec le bon entitlement : ouvrir le lien `/r/<pseudo>` depuis Messages, puis scanner le QR correspondant; confirmer que NovaMeet s’ouvre et capture ce pseudo. Vérifier ensuite avec un backend de test que l’intent pointe au UUID fondateur attendu et qu’un seul nouveau compte est attribué.
5. Sur un appareil sans app : ouvrir le lien, utiliser le bouton App Store, installer, revenir dans Safari au même URL et toucher « Ouvrir NovaMeet ». Confirmer que l’intent serveur garde le même propriétaire et que seul le compte réellement créé produit un referral. Tester aussi le cas où l’utilisateur ne revient pas au lien : aucune attribution ne doit être fabriquée.
6. Contrôler les lignes et compteurs via le backend de test, pas la production. Ne pas scanner/créer de comptes de test en production.

## App iOS / validation native

Les entitlements locaux listent `applinks:novameet-j8czgwt.rork.app`; l’appID observé dans l’AASA correspond au bundle ID et à l’équipe Apple du projet. Cela ne prouve pas l’association active côté appareil : l’AASA publique actuelle ne couvre pas `/r/*`, les Universal Links sont mis en cache par iOS, et l’essai sur matériel reste obligatoire.

Le dépôt contient une CI macOS/Xcode distante. La déclencher exige une opération GitHub distante et peut produire une archive; les workflows peuvent aussi écrire un marqueur de statut. Aucune action n’a été lancée afin de respecter l’interdiction de build 49/publication. Il faut convenir d’un run de validation contrôlé avec build number fixé et TestFlight désactivé avant d’utiliser cette CI.
