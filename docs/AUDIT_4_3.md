# Audit NovaMeet après le rejet 4.3(a) (14/11/2026)

Aucune modification de code n'a été faite dans le cadre de cet audit.

## 1. Situation App Store Connect
- Version 1.0.0 : REJECTED (soumission 795a6c9f…, état UNRESOLVED_ISSUES).
- Builds 1 et 2 : VALID.
- Le texte exact du message d'Apple n'est pas lisible par l'API : à récupérer dans le Resolution Center.
- Bloquant pour la prochaine soumission : prix et disponibilité non renseignés.
- Avertissement : sous-titre fr-FR vide.

## 2. Ce qui fonctionne
- Backend testé en réel le 08/11 avec deux comptes : 68/68 (inscription, publications, likes,
  commentaires, stories, abonnements, messages temps réel, photos, notifications, blocage,
  signalement, suppression de compte).
- Relance du 14/11 impossible : la clé de service nécessaire au test n'est plus disponible
  dans le bac à sable et ne peut pas être affichée par l'agent. À refaire avant soumission.
- Le build se compile (rork checks OK au dernier tour). Aucun test sur iPhone réel.
- Impasses visibles : aucune trouvée, à part les deux éléments « Bientôt » (LIVE, NovaWorld).

## 3. Causes probables du 4.3(a)
1. Concept et interface génériques : fil avec rangée de stories (Instagram), onglet Vidéos
   plein écran avec colonne de boutons à droite et « Pour toi / Abonnements » (TikTok),
   messages privés, profil en grille. Rien de ce que l'app fait n'est propre à NovaMeet.
2. Fiche générique : « social networking app… Explore a new social experience », la fiche
   française est en anglais, mots-clés « social, chat, friends ».
3. Notes de validation trompeuses : elles invitent à « explore NovaWorld », qui n'existe pas encore.
4. Fonctions annoncées non disponibles : « Lancer un LIVE » grisé, NovaWorld en teaser.
5. Nom App Store Connect « NovaMeet (a4063e) », typique d'une app générée en série.

## 4. Corrections nécessaires (sans toucher au design)
- Notes de validation : retirer NovaWorld, lister uniquement ce qui marche, expliquer le concept.
- Fiche : description française en français, sous-titre, mots-clés spécifiques, URL marketing
  et URL de confidentialité.
- Nom : « NovaMeet » (ou variante si déjà pris).
- Prix (gratuit) et disponibilité.
- Retirer la ligne « Lancer un LIVE » grisée du menu Créer (rien n'est supprimé côté fonctionnel).
- Réponse argumentée dans le Resolution Center.

## 5. Améliorations recommandées (différenciation réelle)
Fil conducteur : « Meet Beyond Borders ». Les données pays, ville, langue et fuseau horaire
sont déjà collectées à l'inscription mais presque pas utilisées.

Priorité 1, sans changement Supabase :
- Heure locale de l'autre personne sur le profil et dans la conversation
  (« 21 h 40 à Montréal », indicateur jour/nuit avant d'écrire).
- Traduction sur l'appareil des publications, commentaires et messages (framework Apple
  Translation, gratuit, hors ligne après téléchargement des langues).
- Découverte « Passeport » : personnes et publications par pays, drapeau et ville sur les
  cartes, filtre « Au-delà des frontières » dans le fil.

Priorité 2 :
- Onglet Vidéos repensé (moins calqué sur TikTok) et rangée de stories retravaillée,
  maquettes présentées avant tout changement, thème néon conservé.

Priorité 3, nécessite une migration Supabase (ajout de colonnes uniquement, avec accord) :
- Langues parlées et langues apprises sur le profil, mise en relation pour échange linguistique.

## 6. Questions ouvertes
- Texte exact du rejet.
- Accord sur les priorités ci-dessus et sur une éventuelle migration additive.
- Nom final de l'app, gratuité, pays de disponibilité.

## 7. Réalisé pour le build 3 (14/11/2026)
Choix validés : corrections nécessaires, heure locale, traduction, Passeport et
« Au-delà des frontières », langues parlées et apprises. Pas de refonte Vidéos/stories.
App gratuite, tous pays, nom « NovaMeet ».

- Écran Passeport : carte passeport (pays, ville, heure, langues), « Le monde, maintenant »
  (heure locale des membres suivis, éveillé ou probablement endormi), partenaires d'échange
  linguistique, pays de la communauté puis membres et publications par pays.
- Fil : filtres « Tout » et « Au-delà des frontières » (publications d'autres pays),
  drapeau et ville sur chaque publication.
- Conversation : heure locale et ville sous le nom, bandeau « Il est 05:00 pour Yuki… »
  la nuit, langues parlées dans l'état vide.
- Traduction Apple sur l'appareil (lien « Traduire (Japonais) ») pour publications,
  commentaires et messages reçus, uniquement si le texte est dans une autre langue
  que celle de l'iPhone. Aussi dans le menu contextuel des messages.
- Profil : drapeau, heure locale, langues, pastille « Échange possible ».
- Modifier le profil : « Je parle » (6 max), « J'apprends » (4 max).
- Recherche : par langue, lien vers le Passeport.
- Vie privée : pays, ville et heure n'apparaissent que si le membre active
  « Afficher ma ville, mon pays et mon heure locale ».
- Menu Créer : ligne « Lancer un LIVE » grisée retirée.
- Supabase : migration additive 06 (colonnes de langues), aucune donnée existante modifiée.
- Démo pour Apple : Yuki (Tokyo), Lucas (São Paulo), Maya (Montréal), message de Yuki
  au compte de démo.

Vérifications :
- Compilation simulateur : réussie.
- Test réel backend (deux comptes) : 68/68.
- Test réel au simulateur avec le compte de démo : fil, Passeport, conversation avec Yuki
  (heure, bandeau de nuit, « Traduire (Japonais) », fiche de traduction Apple ouverte).
- Non testé : iPhone physique.
