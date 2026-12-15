# NovaMeet V2 — Mise à jour 1 : audit appels, notifications, conformité App Store

Date : 22 novembre 2026 — build 4 (version 1.0)

## 1. Tests réalisés

### Backend (Supabase réel) — `backend/tests/e2e_calls.ts` : 47/47
Règle anti-harcèlement, RLS, signalisation, occupé / déjà en appel, accepter / refuser / annuler / raccrocher,
appel manqué → notification, limite d'appels sans réponse, expiration des appels fantômes, blocage qui coupe l'appel,
jetons push (RLS, max 10), fonction push (401 sans session, `configured:false` sans clé APNs).

### App sur simulateur iOS (build 4) face à un vrai pair WebRTC (compte Yuki, script headless)
| Scénario | Résultat |
|---|---|
| Appel vocal sortant (app → Yuki) | Connecté (ICE), 1 001 paquets audio reçus de l'app en 20 s, canal de contrôle OK, raccrochage distant OK, entrée « Appel vocal, 00:21 » dans le chat |
| Appel vidéo entrant (Yuki → app), build initial | **Crash** de l'app en répondant (capteur caméra WebRTC) |
| Même scénario après correction | Connecté, 961 paquets vidéo + 763 audio reçus de l'app, aperçu local affiché, « Caméra désactivée » reflète l'état distant |
| Permission micro | Demandée au premier appel, texte français affiché |
| Notification de message (payload identique à la fonction push) | Reçue et affichée (« Yuki Tanaka — On s'appelle ce soir ? ») |
| Toucher la notification → ouverture du chat | **Non vérifié** (le toucher dans le centre de notifications n'a pas d'effet sur le simulateur cloud) |

Captures : `docs/qa/appel-video-connecte.png`, `docs/qa/historique-appel-chat.png`.

### Non testé (impossible ici)
- Appel entre deux iPhone réels, réseau mobile, relais TURN (identifiants ICE gérés par Rork, non lisibles dans la sandbox).
- CallKit et PushKit (désactivés sur simulateur ; nécessitent un appareil).
- Push VoIP (appel entrant app fermée) : nécessite CallKit/PushKit sur un vrai iPhone.

### Push APNs réel (clé fournie le 22/11)
- Message envoyé par Yuki → fonction push → Apple a **accepté 2 notifications** (HTTP 200) vers les jetons sandbox enregistrés par le simulateur.
- Deux faux jetons (sandbox + production) ont été refusés par Apple comme « jeton invalide » puis supprimés automatiquement : la clé et la signature sont donc valides dans les deux environnements.

## 2. Corrections faites pendant l'audit
- **Crash en réponse à un appel vidéo** : `RTCCameraVideoCapturer` forçait un format/cadence que certaines caméras refusent (exception). Remplacé par `CameraCapturer` (AVCaptureSession standard, preset 720p, rotation portrait).
- Détection des caméras recalculée à chaque rendu de l'écran d'appel → calculée une seule fois.
- Permissions `service_role` manquantes sur calls / call_signals / push_tokens (migration 08) : la fonction push n'aurait jamais pu fonctionner.
- Politique de confidentialité intégrée : appels (métadonnées seulement, aucun enregistrement), jeton de notification, micro/caméra, relais TURN, conservation.
- CGU intégrées : section « Appels » (qui peut appeler, limites, blocage, interdiction d'enregistrer sans accord).
- Réglages › Notifications : précise que « Messages » coupe aussi les alertes push.

## 3. Conformité App Store
| Point | Statut |
|---|---|
| 2.1 Fonctionnalités complètes, pas d'écran factice | OK — appels réels, NovaWorld présenté comme « Bientôt disponible » |
| 2.5.1 API publiques | OK — WebRTC (paquet open source), CallKit/PushKit utilisés selon les règles (chaque push VoIP est signalée à CallKit) |
| 2.5.4 Modes d'arrière-plan | audio, voip, remote-notification : tous utilisés par les appels / notifications |
| 4.5.4 Notifications | Non obligatoires, pas de publicité ni de marketing, désactivables |
| 5.1.1 Permissions | Micro et caméra demandés au moment de l'appel, textes explicites en français ; notifications demandées après connexion |
| 5.1.1(v) Suppression de compte | OK — dans l'app, immédiate ; supprime aussi l'historique d'appels et les jetons push |
| 1.2 Contenus générés par les utilisateurs | Signaler / bloquer sur profils, publications, commentaires, vidéos et chat ; CGU acceptées à l'inscription ; le blocage coupe et interdit les appels |
| 5.1.2 Données | Aucun suivi, aucune publicité, aucune revente |
| Chine (CallKit) | CallKit interdit en Chine continentale : si la Chine est dans les pays de disponibilité, Apple peut rejeter. Le code passe sans CallKit pour la vitrine CHN, mais le plus sûr est de retirer la Chine. |
| Chiffrement | `ITSAppUsesNonExemptEncryption = NO` conservé : WebRTC n'utilise que des protocoles standard (DTLS/SRTP/HTTPS), ce qui relève de l'exemption. |

## 4. Déclarations App Store Connect (confidentialité) à mettre à jour
- Contenu utilisateur › « Autre contenu » : déjà déclaré — couvre l'historique d'appels (métadonnées), lié à l'identité, fonctionnalité de l'app.
- Audio / photos-vidéos des appels : **non collectés** (pair à pair, jamais stockés). Ne pas les déclarer comme « Données audio ».
- Identifiants › « ID d'appareil » : non (le jeton push n'est pas un identifiant publicitaire).
- Mettre à jour la politique publiée sur le site (jessylea78.github.io/novameet-site/confidentialite.html) avec le même paragraphe « Appels / Notifications » que dans l'app.

## 4 bis. Mise à jour 2 — NovaGames et sons (22/11)
- 10 jeux : Morpion, Puissance 4, Pierre-Feuille-Ciseaux, Snake, 2048, Memory, Quiz (62 questions), Serpents et échelles, Ludo, Dames. IA locale (minimax / negamax / heuristiques), modes à deux sur le même téléphone.
- En ligne 1 contre 1 (Morpion, Puissance 4, PFC) : coups validés par le serveur (`09_games.sql`), temps réel, invitations depuis le chat avec push, expiration après 10 min, limite de 10 invitations en 10 min, même règle que les appels (abonné ou conversation existante), le blocage termine les parties.
- Classements Monde / Amis, scores solo uniquement, plafond serveur.
- Tests backend réels `backend/tests/e2e_games.ts` : **20/20**. Jeux et IA : compilés, non testés en interaction. Push d'invitation : non testé sur appareil.
- Sons originaux NovaMeet (sonnerie, message, social, invitation) avec réglages par type, synchronisés avec le serveur pour les push.
- Textes légaux de l'app mis à jour (données NovaGames, conservation, conditions). Ajouter le même paragraphe sur le site. App Store Connect : les scores relèvent de « Contenu utilisateur › Autre contenu » / « Données d'utilisation › Interaction avec le produit » si vous souhaitez être exhaustive (liés à l'identité, fonctionnalité de l'app).

## 4 ter. Mise à jour 3 — Multijoueur 2 à 4 joueurs (22/11)
- Rooms en ligne (`10_game_rooms.sql`, fonction `games`) : Ludo, Serpents & Échelles, Memory, Quiz (jusqu'à 4), Dames (1 contre 1), courses de score 2048 et Snake de 2 min (chacun sur son plateau, meilleur score gagne : ce n'est pas une arène partagée).
- Salon (accepter / refuser / lancer dès 2 joueurs), tours validés par le serveur, éléments cachés côté serveur (cartes, bonne réponse), départ = la partie continue à 3+, exclusion d'un joueur inactif après 62 s, blocage = départ, « Rejouer ensemble » dans le même salon (chacun se dit prêt, redémarrage automatique avec scores remis à zéro ; un refus ou un départ ne bloque pas les autres, lancement possible sans les silencieux après 30 s ; 10 min max après la fin), push et bannière d'invitation, reprise depuis « Parties en cours ».
- Tests backend réels : `backend/tests/e2e_rooms.ts` (2 vrais comptes + 2 comptes de test supprimés ensuite). Client iOS : compilé, non testé en interaction.
- Sonnerie d'appel : groove original rythmé (124 BPM, pluck syncopé, petite percussion, boucle sans coupure de 3,9 s), la même pour les appels vocaux et vidéo (`nova_ring.caf`, généré par `brand/make_ring_sound.py`) ; le son des messages est inchangé.
- Revanche en salon testée de bout en bout : `backend/tests/e2e_rematch.ts` (28/28).

## 4 quater. Mise à jour 4 — Photos et vidéos dans la messagerie (22/11)
- Appareil photo réel (photo, vidéo avec le son, 3 min max), galerie photos + vidéos, aperçu avant envoi, compression H.264 720p (540p si trop lourd), miniature JPEG, envoi avec progression, Réessayer / Annuler, lecture dans la conversation avec le son.
- Stockage : bucket privé `private-media/<uid>/dm/<conversation>/`, lecture par URL signée réservée aux membres. Migration additive `11_dm_media.sql` (`media_thumb_path`, `media_duration`).
- Textes d'autorisation caméra et micro élargis à la messagerie (à refléter dans la fiche App Store Connect si besoin : données « Photos ou vidéos », liées à l'utilisateur, non utilisées pour le suivi).
- Tests backend réels : `backend/tests/e2e_dm_media.ts`, 26/26 avec demo et Yuki (envoi, réception, téléchargement exact, son AAC présent, lecture progressive, refus pour un tiers, persistance après reconnexion, nettoyage). Client iOS : compilé, non testé en interaction.

## 4 quinquies. Mise à jour 5 — NovaGames v3 (22/11)
- 13 jeux : nouveaux Pendu, Petit Bac et Dominos (solo/IA et salons en ligne de 2 à 4 joueurs, « Rejouer ensemble » dans le même salon) ; Quiz avec banque locale, catégories, difficulté et nombre de questions ; Snake en vraie 3D (SceneKit, niveaux de vitesse, croix directionnelle).
- Réglages choisis à l'invitation, résumés dans le salon, modifiables par l'hôte dans le salon d'attente et avant une revanche (action serveur `settings`, refusée pendant une partie).
- Anti-triche : mots cachés et mains de dominos stockés dans `game_room_private` (RLS : lecture de sa propre ligne uniquement, aucune écriture client), clé `nonce:manche` pour ignorer les données périmées ; tous les coups validés par la fonction `games`.
- Sécurité vérifiée sur la base réelle : toutes les tables publiques ont la RLS ; aucun droit INSERT/UPDATE/DELETE direct sur les tables `game_*` ; suppression de compte en cascade sur toutes les données de jeu ; invitations refusées entre comptes bloqués.
- Tests serveur réels : `e2e_games_v3` 55/55, `e2e_rooms` 38/38, `e2e_rematch` 28/28 (comptes temporaires `rooms-e2e-*`, nettoyés). Client iOS : compilé sur simulateur, non testé en interaction.

## 4 sexies. Mise à jour 6 — Caméra, Stories, jeux de cartes, Game Center (22/11)
- Petit Bac refait ; caméra commune Stories/messagerie (filtres, effets visage 2D Vision, pas d'ARKit) ; éditeur de story (texte, autocollants, dessin, ville facultative), publication seulement après confirmation.
- 15 jeux : nouveaux 8 américain et Nova Color (nom et graphismes originaux), solo contre 1 à 3 robots (3 niveaux) et salons en ligne de 2 à 4 joueurs, mains privées côté serveur, coups validés par le serveur, « Rejouer ensemble ».
- Test serveur `backend/tests/e2e_cards.ts` : 27/27 (distribution, mains privées, coups refusés, +2, conservation du paquet, parties complètes jusqu'à l'objectif, revanche, départs, forfait).
- Game Center facultatif (bouton dans NovaGames) : classements `novameet.best.<jeu>` et succès `novameet.win.first`, `novameet.win.online`, `novameet.win.<jeu>` à créer dans App Store Connect.
- Nouvelle permission : localisation « quand l'app est active » (ville d'une story seulement).

## 4 septies. Mise à jour 7 — NovaMeet Premium 2026 (23/11)
- Migrations additives appliquées : `14_social_2026.sql` (audience privée, `show_on_profile`, cadrage, réponses/j'aime/modification/signalement de commentaires, `shared_post_id`, présence sans historique, canal de saisie privé, musique des stories, `user_sounds`) et `15_sound_mime.sql` (types audio m4a/aac dans `private-media`). Retour arrière en commentaire dans chaque fichier.
- Fonction `share-preview` déployée (page web d'un lien : contenu seulement pour une publication publique d'un compte public ; sinon « restreint » ou « indisponible »).
- Test serveur réel `backend/tests/e2e_social_2026.ts` : **50/50** avec 3 comptes temporaires `qa-social-*` supprimés à la fin (audiences, profil, commentaires, j'aime, modification, signalement, favoris privés, partage en conversation, présence masquable, canal de saisie réservé aux membres, sons personnels privés, musique lisible par les seuls spectateurs autorisés, blocage, page de partage).
- Client iOS : filtres beauté/visage par catégories (Vision + Core Image sur l'appareil), musique des stories, découpe vidéo, effets sonores originaux des jeux (synthétisés sur l'appareil, désactivables), confettis de victoire. Compilé sur simulateur ; non testé en interaction ni sur appareil.
- Confidentialité App Store Connect : ajouter « Données audio » (sons personnels enregistrés/importés, liés à l'utilisateur, fonctionnalité de l'app, pas de suivi). Les données du visage ne sont pas collectées (traitement sur l'appareil). Texte micro mis à jour.
- Universal Links : entitlement `applinks:jessylea78.github.io` ; fichier `apple-app-site-association` à publier à la racine du site (voir `web-share/`), capacité Associated Domains à activer sur l'App ID.

## 4 octies. Mise à jour 8 — Refonte visuelle NovaGames (23/11)
- Rendu 2.5D des 15 jeux (plateaux en relief texturés, pions et jetons à tranche, cartes et dominos avec épaisseur, animations de chute, saut, retournement ; Snake 3D avec bloom). Règles, réseau, autorité serveur et Game Center inchangés.
- Aucune nouvelle donnée collectée : aucune déclaration de confidentialité à modifier.
- AASA : ajout du chemin `/novameet-site/p` (sans barre finale). Compilé sur simulateur ; non testé sur appareil.

## 5. Configuration restante
1. Clé APNs : fournie et vérifiée auprès d'Apple.
2. Capacité « Push Notifications » active sur l'App ID `app.rork.vfshalqd7dzrrfyc7qzi1` (sinon échec de signature).
3. Disponibilité : retirer la Chine continentale (recommandé).
4. Ancienne fiche `com.zola.novameet` (app 6798668163) à supprimer pour libérer le nom.
5. Test sur deux iPhone réels via TestFlight avant soumission.
6. Associated Domains sur l'App ID + publication de `web-share/root-site/` dans le dépôt `jessylea78.github.io` et de `web-share/novameet-site/p/` dans `novameet-site`.
7. Confidentialité : déclarer « Données audio » ; mettre la politique du site à jour avec les nouvelles sections de l'app (présence, sons, filtres, favoris et partage).

## 4 nonies — OWNER, fondateurs, sécurité (2026-12-15)
- Migration `backend/migrations-audit/16_owner_roles.sql` (appliquée, additive, rollback en fin de fichier) : `app_roles`, `founder_invitations`, `feature_flags` (distribution Coins, rémunération, certification, LIVE désactivés), `login_history`, `editorial_profiles` / `editorial_posts` (source et licence obligatoires), `referrals`, `nova_coin_ledger` (inactif), `certification_requests` + bucket privé (collecte désactivée).
- OWNER : `claim_owner()` n'accorde le rôle qu'à novameet.contact@gmail.com, e-mail confirmé, session TOTP (aal2). Fondateurs : `claim_founder()` atomique (verrou, plafond 100, numéro 002 réservé).
- Tests : `backend/tests/rls_owner_roles.sql`, 12 contrôles exécutés côté serveur dans une transaction annulée (aucune donnée créée). `profiles.is_verified` n'est pas modifiable par les clients.
- Compte OWNER créé le 2026-12-15, en attente de confirmation par e-mail.
- Restant : enrôlement TOTP dans l'app, `claim_owner` après confirmation, interface Swift (badges, espace fondateur, lettre, administration), profils éditoriaux et publications, LIVE, certification, vérification visuelle de NovaWorld.

## 4 decies — Finalisation et distribution (2026-12-15, soir)
### Fait
- Compilation iOS verte (`rork checks`). Corrections : `LiveEngine` (fabrique de connexions WebRTC), `OwnerAdminView.row` (destination générique), sections de `AdminUserDetailView`.
- Migration 30 : notification `founder_welcome` (texte exact demandé), insérée une seule fois pour l'OWNER ; ouvre l'Espace fondateur (enveloppe noire, sceau doré, lettre).
- Migration 31 : 332 photos éditoriales sous licence libre (domaine public, CC0, CC BY, CC BY-SA), crédit dans la légende ; 24 publiées le 15/12, puis 1 par jour et par profil jusqu'au 12/01/2027 (max 3 publications par profil et par jour). Échantillon de 31 URL testé : 0 erreur.
- LIVE réel (WebRTC, spectateurs, commentaires, réactions gratuites) accessible à l'OWNER seul tant que le flag `live` est désactivé.
- Centre OWNER : certifications, signalements, 13 profils et statistiques, flags, sessions, journal d'audit, calendrier éditorial.
- Fêtes : bonnet sur le logo de l'accueil, flocons discrets, décor léger des profils ; Noël jusqu'au 26/12, Nouvel An du 27/12 au 03/01, retour automatique ensuite. Icône inchangée.
- Scan de sécurité : 0 critique. 27 avertissements : fonctions SECURITY DEFINER exécutables par `anon` (déclencheurs et utilitaires, sans données exposées) et bucket `media` public (voulu : photos publiques).
- Build 1.0.3 (19) envoyé sur TestFlight.

### Désactivé ou reporté (volontairement)
- Flags `false` : `live`, `certification_intake`, `rewards_payouts`, `nova_coins_distribution`. Rewards affiche « Bientôt disponible ».
- Mini Nova, améliorations des jeux, 20 fonctions sociales, saisonnier complexe, recherche massive de médias, Game Center ASC.
- Vidéos éditoriales : 0 pour l'instant (non bloquant). Caméra : l'ancienne capture est conservée, la nouvelle caméra à filtres n'est pas branchée.

### Actions humaines
1. Confirmer l'e-mail OWNER, puis Réglages → Sécurité et 2FA → activer le TOTP (le centre admin exige une session TOTP).
2. Configurer le SMTP Brevo (formulaire sécurisé), après avoir régénéré la clé dans Brevo.
3. Tester le build 19 sur iPhone (appels, LIVE à deux appareils, caméra, push, liens universels).
4. Avant la soumission : se connecter à Apple dans Rork (déclarations de conformité) et répondre aux questions d'âge restantes (rencontres/relations, localisation partagée).

## 4 undecies — Activation prioritaire et soumission (2026-12-15, fin de journée)
### Fait
- État serveur vérifié : rôle OWNER n° 001/100, e-mail confirmé, notification `founder_welcome` présente, flag `founder_program` actif.
- Espace fondateur : étoile et pastille « OWNER · 001/100 » ; carte « Gestion OWNER » (statut TOTP réel, centre admin, invitations, certifications, profils officiels).
- Nova Rewards : cumul réel des 13 profils gérés (30 jours et depuis la création) ; message d'erreur avec nouvel essai au lieu d'un chargement sans fin.
- Invitations et parrainages : déjà complets (QR, 5 modèles de stories, historique, antifraude serveur, liens /i/). Page web /i/ : bouton « Télécharger sur l'App Store ».
- SMTP Brevo vérifié : demande de réinitialisation acceptée par Supabase (HTTP 200, aucune erreur d'envoi).
- Scan de sécurité : 0 critique. Revue App Store automatique : 0 rejet prévu ; avertissements : modération sans filtre automatique de mots (signalement, blocage et modération OWNER existent), textes d'autorisation en français seulement, suppression de compte (vérifiée : `auth.admin.deleteUser`).
- Build 20 (TestFlight) puis build 21, lié au commit `4b44a8b`, soumis à App Review le 15/12 (version 1.0.3, état READY_FOR_REVIEW → en attente d'Apple).
- Confidentialité Apple mise à jour : e-mail, nom, identifiant, photos/vidéos, audio, messages, contenu utilisateur, position approximative, interactions, autres données ; téléphone et position précise retirés (non collectés). Âge : messagerie, contenu utilisateur, réseau social, ville partagée en story ; pas de rencontres amoureuses, pas de publicité ni de jeux d'argent.

### Reste à faire (humain)
- Activer le TOTP OWNER (Espace fondateur → Double authentification).
- Régénérer la clé SMTP Brevo puis la remettre dans Rork si ce n'est pas déjà fait.
- Tests physiques : LIVE à deux appareils, caméra, push, liens universels.
- Plus tard : filtre automatique de mots interdits ; textes d'autorisation en anglais.

## 4 duodecies — Finalisation du 15/12/2026
- Migration 32/33 : `founder_overview()` (membres réels, places restantes en tenant compte du n° 002 réservé), `owner_network_stats()` (cumul Rewards côté serveur), journal `editorial_reclassification_log` (88 photos hors thème masquées, non supprimées). Rollback en commentaire de la 32.
- Badges : badge bleu après le nom (OWNER/officiel), couronne dorée (+ étoile OWNER seulement) au-dessus de la photo (`ProfileCrownView`).
- Noël : guirlande d'emojis déplacée en bas d'écran, plus de chevauchement des titres.
- Build 22 (1.0.4) en TestFlight seul ; 1.0.3 (21) en revue, non touchée.
- Non fait / désactivé : TOTP OWNER (action de l'utilisatrice), LIVE (flag false), certification (flag false), tests physiques.

## 4 terdecies — Reconnexion rapide (16/12/2026)
- `Core/RememberedAccounts.swift` : comptes mémorisés (jusqu'à 5). Métadonnées en Keychain sans secret ; jetons de session en Keychain avec contrôle d'accès `.userPresence` (Face ID / code). Aucun mot de passe stocké.
- Déconnexion simple : le compte est mémorisé et la session locale oubliée sans révocation serveur (`NovaAuthStorage.wipeLocal`). « Tout déconnecter » révoque côté serveur et retire le compte.
- Écran de connexion : bulles de profils, reconnexion Face ID, retrait d'un compte, « Se connecter à un autre compte ». Session révoquée/expirée : message + e-mail prérempli (la 2FA reste exigée par le serveur selon le niveau de session).
- Profil : raccourci « Espace fondateur » pour OWNER/fondateurs.
- Parrainages/invitations/fondateurs : déjà en place (voir 4 undecies/duodecies), non retouchés ; partages réseaux via schémas déclarés dans NovaMeet-Info.plist.
- Non traité à ce stade : LIVE, caméra/filtres, certification, 20 fonctions sociales, iPad, jeux, modération. Restent désactivés/en l'état.
- Non testé sur appareil : Face ID, restauration de session.

## 4 quaterdecies — Révocation des sessions, vérification parrainages et fondateurs

- Révocation : le retrait d'un compte mémorisé (Face ID requis) révoque la session serveur de cet appareil (`signOut(scope: .local)` via un client temporaire en mémoire). Si les jetons sont illisibles, retrait local et message vers « Tout déconnecter ». Compilé, non testé sur iPhone.
- Parrainages classiques (revue de code et de fonctions SQL) : `register_referral_by_username` refuse son propre code, les comptes de plus de 2 jours et les doublons ; statut `pending` ; n'attribue jamais le statut fondateur. Table `referrals` vide à ce jour (aucun faux parrainage). Page `/i/$code` : code copiable, ouverture `novameet://invite/`, lien App Store.
- Invitations fondateurs : `create_founder_invitation` (OWNER, jeton stocké haché), `claim_founder` (verrou, numéros 3 à 100, 002 réservé, jeton à usage unique et expirable).
- Drapeaux `feature_flags` : `live`, `certification_intake`, `rewards_payouts`, `nova_coins_distribution` restent à false.
- Non traités dans ce tour (laissés désactivés ou en l'état) : LIVE, certification, nouvelles publications, 20 fonctions sociales supplémentaires, Mini Nova étendue, iPad, jeux, filtre de mots automatique, traduction anglaise des textes d'autorisation.

## 4 quindecies — Autorisations anglaises, caméra, certification, modération LIVE (build suivant le 24)

- Messages d'autorisation Apple traduits : `en.lproj/InfoPlist.strings` (anglais, langue de repli) et `fr.lproj/InfoPlist.strings` (français), région `fr` ajoutée.
- Rewards vérifié en base : 1 492 publications éditoriales (1 160 textes, 332 photos, 0 vidéo), 9 comptes, 16 vues, 5 j'aime, 9 abonnements. Les zéros des profils officiels sont réels (aucune activité), pas un défaut de calcul. `founder_overview` : 1 membre, 98 places, 002 libre.
- Caméra : objectifs multiples (ultra grand-angle, grand-angle, téléobjectif selon l'appareil) avec zoom par pincement (0,5x à 10x), autofocus, exposition et balance continues, faible luminosité, HDR vidéo automatique, stabilisation vidéo, photos en résolution maximale et priorité qualité. 4K non activée (le traitement des filtres image par image se fait en 1080p).
- Certification : l'approbation pose `is_verified` (badge bleu) et la révocation le retire (côté serveur, OWNER aal2). Bouton « Révoquer la certification » ajouté. `certification_intake` reste à false : aucune collecte de documents.
- LIVE : appui long sur un commentaire = Masquer ses commentaires, Exclure, Bannir (hôte, via `moderate_live`), Signaler, Bloquer (tous). Flag `live` reste à false.
- Filtre automatique de mots : abandonné à la demande de l'utilisatrice (aucun ajout).
- Non réalisé à ce stade : filtres dans le LIVE, LIVE collectif lancé depuis l'app, 480 vidéos éditoriales (0 sur 480, aucune source de vidéos à droits vérifiés), 28 photos manquantes (332 sur 360), la plupart des 20 fonctions sociales (brouillons, collaborations, republications, amis proches, stories à la une, notes, chaînes, groupes, messages vocaux, épinglage, carrousels, musique de profil, Memories, personnalisation du fil, contrôle des commentaires), iPad (app iPhone seulement), refonte des jeux.

## 4 sexdecies — build 26 (1.0.4)
- LIVE : filtres temps réel (beauté, maquillage, effets, intensité) appliqués à la vidéo envoyée (`CameraCapturer.setLook`, identité par défaut : appels inchangés) ; lancement collectif depuis l'app (1 à 3 invités, `kind` corrigé en `individual`/`collective`). Flag `live` toujours à false. Non testé sur appareil.
- iPad : famille d'appareils 1,2, orientations iPad, colonne centrée (860 pt) en classe régulière ; NovaWorld non touché. Captures ASC iPad non préparées.
- Non réalisés (documentés) : mode 4K sans filtre, dépôt de demande de certification, 20 fonctions sociales (hors existantes), 28 photos et 480 vidéos (licences à vérifier média par média), améliorations jeux.

## 4 septdecies — build 27 (1.0.4)
- 4K : bouton « 4K » en mode vidéo (preset 3840x2160 si l'appareil le permet, filtres désactivés en 4K, 1080p conservé avec filtres) ; export DM 1080p pour les sources ≥ 2000 px. Non testé sur appareil.
- AR : `Camera/ARMasksView.swift` (ARKit suivi du visage + SceneKit : masques Néon, Clown, Lunettes, Chat, Couronne, réactions bouche/sourire, capture photo), proposé seulement si TrueDepth disponible ; session classique mise en pause pendant l'AR. Non testé sur appareil.
- Certification : migration 34 (RPC `request_certification`, `cancel_certification_request`, `delete_my_rejected_certifications`) et parcours de demande sans document dans `CertificationView` ; inactif tant que `certification_intake` = false ; validation/refus/révocation OWNER inchangés. Vérification d'identité automatique : aucun service gratuit identifié.
- Social : publications épinglées (3 max) et contrôle des commentaires (tous, abonnés, amis mutuels, personne) depuis le menu de la publication.
- Publications : migration 35, 28 photos Wikimedia Commons à licence vérifiée (CC0, domaine public, CC BY, CC BY-SA) : 360 photos sur 360. Vidéos : 0 sur 480 (Commons ne fournit que webm/ogv illisibles par iOS ; Pexels/Pixabay exigent une clé API à fournir).
- Optimisation : cache réseau (64 Mo mémoire, 400 Mo disque) pour les images.
- Non réalisés : brouillons, collaboratives, republications, amis proches, stories à la une, notes, chaînes, groupes, vocaux, traduction, mode invisible complet, carrousels, musique de profil, calendrier, Trends, Memories, personnalisation du fil ; refonte des 15 jeux ; adaptation iPad écran par écran ; captures iPad.

## 4 octodecies — build 28 (1.0.4)
- Jeux : couche commune premium (orbes lumineux animés derrière chaque plateau, désactivés si « Réduire les animations » ; retour haptique d'entrée ; carte de fin avec halo, apparition en fondu, vibration succès/échec). Multijoueur, invitations, classements et Rejouer ensemble non modifiés. Pas de Game Center. Hub : grille adaptative (2 colonnes iPhone, plus sur iPad).
- Social : écran « Espace social » (Réglages > Compte) branché sur les tables Supabase existantes avec RLS : note de profil 24 h, amis proches (amis uniquement), brouillons texte, préférences du fil (mode, hashtags masqués) ; bouton « Republier » dans le menu des publications des autres. Non testé sur appareil.
- iPad : colonne portée à 980 pt, grille des jeux adaptative. Adaptation écran par écran (multi-colonnes) et captures ASC iPad non faites.
- Non réalisés : publications collaboratives (UI), stories à la une, chaînes, groupes de discussion, messages vocaux, mode invisible complet, carrousels, musique de profil, Trends, Memories ; refonte graphique propre à chacun des 15 jeux ; pagination/requêtes (hors cache déjà fait) ; 480 vidéos (reporté, sans clé API).

## 4 novodecies — build 29 (1.0.4)
- Chaînes communautaires : création (propriétaire ajouté comme membre), publication par le propriétaire, invitation d'amis, lecture paginée (30 par page, chargement à la fin de liste) ; tables `channels`, `channel_members`, `channel_posts` avec RLS existante. Non testé sur appareil.
- Nova Trends : hashtags les plus utilisés sur 3 jours (publications publiques déjà publiées), lien vers la page du hashtag.
- Déjà en place : le fil est paginé par curseur `before`.
- Non réalisés : publications collaboratives (interface), stories à la une (interface), groupes de discussion, messages vocaux, mode invisible complet, carrousels, musique de profil, Memories ; refonte propre à chacun des 15 jeux ; iPad multi-colonnes et captures ASC ; pagination des messages et chargement différé des vidéos ; 480 vidéos.

## 4 vicies — build 30 (1.0.4)
- Stories à la une : création depuis ses stories actives (`story_highlights`, `highlight_items`, RLS existante), liste et suppression dans l'Espace social. Pas encore affichées sur le profil public.
- Publications collaboratives : invitation d'un ami depuis le menu de ses publications (`post_collaborators`, statut pending) ; acceptation ou refus dans l'Espace social. Pas encore d'affichage des co-auteurs sur la publication.
- Déjà existant : masquage de la présence (`hide_presence`, Réglages). Non testé sur appareil.
- Non réalisés : groupes de discussion, messages vocaux, carrousels, musique de profil, Memories ; refonte propre à chaque jeu ; iPad multi-colonnes ; pagination des messages.
- App Store : la 1.0.4 n'existe pas encore dans ASC ; la 1.0.3 (21) est en attente de revue, ce qui empêche de préparer une autre version ; la classification d'âge reste une action manuelle ; la publication automatique après approbation est déjà active sur 1.0.3.

## 4 unvicies — builds 31-32 (1.0.4)
- LIVE public : migration 37 (`start_live` réservé aux 18 ans et plus pour l'hôte et les co-animateurs, OWNER exempté ; `feature_flags.live = true`, interrupteur OWNER conservé). Mention « accès OWNER » retirée ; « Lancer un LIVE » dans Créer ; bandeau « En direct maintenant » sur l'accueil. Gratuit, sans Premium, certification ni minimum d'abonnés. Diffusion entre plusieurs comptes non testée sur appareils.
- Social (compilé) : stories à la une sur le profil, co-auteurs, migration 36 (amis proches, lecture des co-auteurs, 4 tests réussis), fil personnalisé, brouillons dans Créer, visibilité Amis proches, interrupteur mode invisible (sans accusés de lecture ni indicateur de saisie), groupes, messages vocaux, carrousels (10 médias), musique de profil, Nova Memories, profils masqués réaffichables.
- Notifications : migration 39 (invitations de collaboration, publications de chaîne avec préférence `notify_channels`), 4 tests réussis ; ouverture de l'écran correspondant au toucher.
- Jeux : thème propre aux 15 jeux (matières, sons, haptics, distribution animée, fin personnalisée), habillage des écrans en ligne ; logique multijoueur intacte.
- iPad : barre latérale, Accueil et Messages en deux colonnes, Paramètres liste + détail. Profils, vidéos et LIVE en colonne lisible seulement ; captures iPad non faites.
- Optimisation : pagination des messages (50), lecteur vidéo seulement pour la vidéo visible, images réduites à 1536 px, colonnes explicites pour posts, commentaires et stories.
- Corrections iPhone : décor de Noël masqué au-dessus de la barre d'onglets, nom OWNER sur une ligne avec le badge bleu juste après.
- Ce qui a été réellement testé : compilation, tests des règles Supabase des migrations 36 et 39. Tout le reste reste à tester sur appareil.

## 4 duovicies — build 33 (1.0.4, source `a784cce`, envoi `f47e0466-8689-413c-aef8-aef820567e99`, TestFlight uniquement)
- LIVE : cause de l'écran noir corrigée (piste vidéo vide d'un spectateur affichée en plein écran chez l'hôte ; offres perdues quand l'expéditeur n'était pas encore connu). Offre unique par pair, relecture des signaux toutes les 3 s tant qu'un pair n'est pas connecté (15 s ensuite), reconstruction après 12 s de coupure, STUN gratuit en secours. Grille de tous les diffuseurs, avatar et raison affichée si pas d'image, bandeau de reconnexion, bannière micro/caméra refusés. Formulaire toujours visible : le serveur décide (18+, interrupteur OWNER). Réactions festives retirées.
- Date de naissance : migration 42 appliquée (saisie unique puis verrouillage, demande de correction examinée par l'OWNER via `review_birth_date_correction`). Aucune date modifiée. jessy78 a 20 ans et passe la règle 18+ ; lea69 et novameet n'ont pas de date et sont invités à la saisir. Pas encore d'écran OWNER pour les demandes. Règle non testée par un test automatisé (seule sa présence en base est vérifiée).
- Notifications : migration 41 appliquée (colonnes `match_id`, `room_id`, `live_id`), fonctions `push` et `games` redéployées avec `type`, `recipient_id`, `notification_id`. Toucher une notification ouvre le contenu exact ou « Ce contenu n'est plus disponible ».
- Audio/vidéo : session audio forcée en lecture (fin du son par l'écouteur), lecteurs arrêtés et libérés en quittant, un seul lecteur à la fois, vocaux : micro coupé en quittant la conversation et relâchement rapide géré.
- Autorisations : écran Paramètres > Autorisations, demandes au moment de l'action, chemin vers Réglages si refus.
- 2FA : « Configurer sur cet appareil » (`otpauth://`), copie de la clé (expire en 120 s), configuration manuelle guidée, QR conservé. L'e-mail n'est pas présenté comme un équivalent.
- Jeux : 15 couvertures dessinées intégrées (hub, détail, invitation, salon, fin de partie), confettis enrichis, figées si Réduire les animations.
- Festif : migration 40 (5 thèmes désactivés), décor retiré de l'app. Mini Nova : astuces contextuelles, réglage pour les couper.
- Réellement testé : compilation réussie. Tout le reste (LIVE multi-appareils, push, audio, 2FA, jeux, iPad) reste à tester sur appareil.
