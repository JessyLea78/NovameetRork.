# NovaMeet 1.0.6 — contenu de la version (build 39)

Branche : `coordination/arena-handoff`. Aucune publication effectuée.

## Ce que contient cette version

1. **Réponses aux stories** — on peut répondre en texte à une story, dans le lecteur,
   sous les réactions. Règle de saisie 1 à 500 caractères, identique à la contrainte de la base.
2. **Invitations fondateurs par recherche** — dans l'admin, on retrouve une personne par
   nom ou identifiant puis on lui adresse une invitation, sans changer l'invitation par lien existante.
3. **Miniatures vidéo** — clé de cache stable et rafraîchissement à 7 jours (moins de données
   téléchargées et moins de bande passante).
4. **Robustesse serveur** — si une fonctionnalité n'est pas encore déployée côté base,
   l'interface la masque au lieu d'afficher une erreur (aucun crash, aucune boucle d'erreurs).
5. **Conformité App Store** — manifeste de confidentialité complété (API d'horodatage des
   fichiers du cache), chiffrement déclaré non exempt.

## Version et build

| Champ | Valeur |
|---|---|
| `CFBundleShortVersionString` | **1.0.6** |
| `CFBundleVersion` | **39** |
| Bundle | `app.rork.vfshalqd7dzrrfyc7qzi1` |
| Équipe | `RDJBD672X4` |

## Texte « Nouveautés » prêt à coller dans App Store Connect

> Cette mise à jour apporte trois choses très demandées.
> Vous pouvez désormais répondre à une story par un message, directement depuis le lecteur.
> L'équipe peut inviter un fondateur en le retrouvant par son nom ou son pseudo, sans avoir
> à échanger un lien. Enfin, les miniatures des vidéos se chargent plus vite et se rafraîchissent
> d'elles-mêmes après une semaine.
> Comme toujours : corrections discrètes, aucune publicité, aucun pistage.

## Points à trancher avant l'envoi

- La version **1.0.5 (build 38) est encore en attente de revue Apple**. Soumettre 1.0.6 la
  remplace : c'est une décision produit, rien n'a été fait de ce côté.
- Les fonctionnalités 1 et 2 dépendent des migrations 46 et 47, **non appliquées**. Tant qu'elles
  ne le sont pas, elles restent masquées dans l'app (comportement voulu, testé).
