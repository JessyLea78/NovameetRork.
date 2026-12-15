# NovaMeet — Game Center : identifiants utilisés dans le code

Source de vérité : `ios-novameet/NovaMeet/Games/GameCenterManager.swift` et `GameKit.swift`
(`GameKind.scoreKey` / `roomKey`). Game Center est optionnel et activé par l'utilisateur
(Hub des jeux) ; les scores et succès ne sont envoyés que si le joueur est connecté.
Entitlement présent : `com.apple.developer.game-center` (NovaMeet.entitlements).

## Classements (leaderboards)

Tous : type `BEST_SCORE`, format `INTEGER`, ordre décroissant (DESC, le plus grand score en tête).
Soumis via `GameCenterManager.submit(score:for:)` → `GKLeaderboard.submitScore` avec
l'identifiant `novameet.best.<scoreKey>`, uniquement pour les jeux à score (`scoreKey != nil`).

| Identifiant | Nom FR | Score soumis | Ordre |
|---|---|---|---|
| `novameet.best.snake` | Snake — Meilleur score | Points du Snake (plafonné à 2000) | DESC |
| `novameet.best.2048` | 2048 — Meilleur score | Score de fusion du 2048 (plafonné à 4 000 000) | DESC |
| `novameet.best.memory` | Memory — Meilleur score | Score final solo (paires + bonus temps/coups, plafonné à 5000) | DESC |
| `novameet.best.quiz` | Quiz — Meilleur score | Points du quiz solo (100 + bonus de rapidité par bonne réponse) | DESC |
| `novameet.best.hangman` | Pendu — Meilleur score | Points cumulés des mots trouvés avant la défaite | DESC |

## Succès (achievements)

Tous : 100 % (`percentComplete = 100`), bannière affichée, non répétés.
Soumis via `GameCenterManager.reportWin(_:online:)`. En mode en ligne, `novameet.win.online`
est débloqué en plus du succès du jeu. Le suffixe est `GameKind.roomKey`, ou le `rawValue`
du jeu quand `roomKey` est nil (Morpion, Puissance 4, Pierre-Feuille-Ciseaux).

| Identifiant | Nom FR | Condition |
|---|---|---|
| `novameet.win.first` | Première victoire | Première victoire, quel que soit le jeu |
| `novameet.win.online` | Victoire en ligne | Victoire en partie en ligne (salle ou match 1v1) |
| `novameet.win.snake` | Victoire au Snake | Victoire en course de score en ligne |
| `novameet.win.tictactoe` | Victoire au Morpion | Battre l'IA au Morpion (local) ou gagner en ligne |
| `novameet.win.quiz` | Victoire au Quiz | Quiz solo terminé, ou victoire en ligne |
| `novameet.win.memory` | Victoire au Memory | Memory solo terminé, ou victoire en ligne |
| `novameet.win.connect4` | Victoire à Puissance 4 | Battre l'IA à Puissance 4 (local) ou gagner en ligne |
| `novameet.win.ludo` | Victoire au Ludo | Battre l'IA au Ludo (local), ou gagner en ligne |
| `novameet.win.snakes_ladders` | Victoire à Serpents & Échelles | Arriver en case 100 avant l'IA (local), ou gagner en ligne |
| `novameet.win.checkers` | Victoire aux Dames | Battre l'IA aux Dames (local), ou gagner en ligne |
| `novameet.win.2048` | Victoire au 2048 | Atteindre la tuile 2048, ou gagner la course de score en ligne |
| `novameet.win.rps` | Victoire à Pierre-Feuille-Ciseaux | Gagner le match contre l'IA (local) ou en ligne |
| `novameet.win.hangman` | Victoire au Pendu | Trouver un mot au Pendu, ou gagner en ligne |
| `novameet.win.petitbac` | Victoire au Petit Bac | Terminer en tête contre les robots (local), ou gagner en ligne |
| `novameet.win.dominoes` | Victoire aux Dominos | Atteindre le score cible en premier (local), ou gagner en ligne |
| `novameet.win.crazy_eights` | Victoire au 8 américain | Atteindre le score cible en premier (local), ou gagner en ligne |
| `novameet.win.novacolor` | Victoire à Nova Color | Atteindre le score cible en premier (local), ou gagner en ligne |

## État App Store Connect

- App : NovaMeet (`6832345986`), bundle `app.rork.vfshalqd7dzrrfyc7qzi1`.
- Vérifié le 2026-12-15 : aucun classement ni succès Game Center existait.
- Créés (création uniquement, aucune release/soumission) avec localisation fr-FR :
  les 5 classements et les 17 succès ci-dessus.
