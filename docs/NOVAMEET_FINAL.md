# NovaMeet — Dossier de livraison (8 novembre 2026)

État : **app et backend fonctionnels et testés côté serveur. Pas encore prête pour la publication** : il manque les tests sur iPhone et les configurations listées dans la section 4.

---

## 1. Tests réussis (exécutés réellement)

### Test réel de bout en bout — `backend/tests/e2e_two_accounts.ts` — **68/68**
Trois comptes jetables (A, B, D) sur le vrai projet Supabase, avec les mêmes requêtes que l'app, puis suppression par la vraie fonction `delete-account`.
- Connexion e-mail ; mauvais mot de passe refusé ; profil créé à l'inscription (pays, ville, langue) ; pays et badge vérifié non modifiables.
- Sans connexion : aucune donnée lisible.
- Avatar dans le bucket public ; fichier HTML refusé.
- Photos, vidéos et stories dans le bucket privé ; envoi dans le dossier d'un autre refusé.
- Publications texte, photo « Amis » et vidéo ; fil de l'Accueil (requête de l'app) ; onglet Vidéos.
- Inconnu : ne voit ni le contenu « Amis », ni ses fichiers, ni les stories « Amis ».
- Amis (abonnement mutuel) : voient le contenu « Amis », la story, les fichiers par URL signée ; réaction à la story.
- Like, commentaire, favori, compteurs, vue de vidéo.
- Notifications (abonnement, like, commentaire, message), en temps réel ; « tout marquer comme lu ».
- Conversation, message reçu en temps réel (< 1 s), photo en message, badge non lus, accusé de lecture en temps réel.
- Un tiers ne peut ni lire, ni écrire, ni recevoir les messages d'une conversation.
- Recherche de profil ; signalement ; blocage (contenu masqué, conversation impossible).
- Mot de passe oublié : lien collé ou code à 8 chiffres ; ancien mot de passe refusé ; lien à usage unique.
- Inscription confirmée par code à 8 chiffres (test séparé `signup_code`).
- Apple activé côté serveur.
- Suppression de compte : compte, données et fichiers effacés, reconnexion impossible, autres comptes intacts.

### Sécurité de la base — `backend/tests/rls_multi_account.sql` — **55/55**
### Contrôle du déploiement — `backend/tests/verify_deployment.sql` — conforme
RLS activée sur toutes les tables, aucun droit pour les visiteurs non connectés, bucket privé, temps réel sur `messages`, `notifications`, `conversation_members`.

### Compilation
- Build simulateur iOS : réussi.
- Le build **Release signé** (appareil) n'est fait que lors de l'envoi vers TestFlight (étape 5).

---

## 2. Tests non effectués

- L'interface sur un vrai iPhone (tous les écrans, les différentes tailles d'iPhone, le clavier, le défilement).
- Lecture vidéo, envoi depuis la photothèque, enregistrement dans la photothèque sur appareil.
- Une vraie connexion Sign in with Apple.
- Réception de vrais e-mails (pas de SMTP configuré).
- Le temps réel affiché dans l'app (seul le serveur est testé).
- Google et Facebook (désactivés, boutons masqués).
- Notifications push (non développées).

### Liste des tests à faire sur deux iPhone (comptes A et B)
1. A s'inscrit, reçoit l'e-mail et saisit le code à 8 chiffres.
2. B se connecte avec Apple.
3. A publie une photo « Amis », une vidéo publique, un texte et une story.
4. B ne voit pas la photo « Amis ». B s'abonne à A, A s'abonne à B : B voit la photo et la story.
5. B like, commente, met en favori, réagit à la story. A voit les notifications et le badge.
6. A et B échangent des messages texte et photo ; badge non lus ; accusé de lecture.
7. B enregistre une vidéo dans sa photothèque (demande d'autorisation affichée).
8. B recherche A ; signale une publication ; bloque A : le contenu de A disparaît ; B débloque A dans les Réglages.
9. B utilise « Mot de passe oublié » avec le code reçu.
10. A modifie son profil (photo, bannière, bio, compte privé).
11. A supprime son compte : reconnexion impossible, B n'est pas affecté.
12. Refaire 1 à 6 sur un petit iPhone (SE / mini) et un grand (Pro Max).

---

## 3. Problèmes bloquants pour la publication Apple

1. **E-mails** : sans SMTP, Supabase n'envoie que 2 e-mails par heure et seulement aux adresses de l'équipe → les inscriptions réelles et celle du testeur Apple échouent.
2. **URL de politique de confidentialité et URL de support** obligatoires dans App Store Connect, et une **adresse e-mail de contact** réelle (la page Contact de l'app renvoie pour l'instant vers la fiche App Store).
3. **Compte de démonstration** pour l'équipe de revue Apple (identifiants saisis dans App Store Connect, jamais dans le chat).
4. **iPad** : l'app est déclarée compatible iPad (`TARGETED_DEVICE_FAMILY = 1,2`). Apple exigerait des captures iPad et testerait sur iPad. Recommandé : passer en iPhone seulement, ou fournir les captures iPad.
5. **Site URL Supabase** = `http://localhost:3000` : à remplacer par votre site (utilisé dans les e-mails).
6. **Tests sur appareil** (section 2) non réalisés.

---

## 4. Configuration à faire vous-même

Aucun secret ne doit être collé dans le chat. Utilisez le formulaire sécurisé de Rork, ou les scripts ci-dessous avec des variables d'environnement.

### SMTP (obligatoire)
1. Créez un compte gratuit Brevo ou Resend et vérifiez votre domaine d'envoi (enregistrements DNS SPF/DKIM).
2. Récupérez : hôte, port, utilisateur, mot de passe / clé, adresse d'expédition.
3. Lancez `backend/scripts/configure-smtp.sh` avec `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `SMTP_SENDER_EMAIL`, `SMTP_SENDER_NAME` et `SUPABASE_ACCESS_TOKEN` en variables d'environnement (ou demandez-le à Rork via le formulaire sécurisé). Le script applique ensuite automatiquement les modèles d'e-mail français (`backend/email-templates/`).
4. Dans Supabase → Authentication → URL Configuration : mettez **Site URL** sur votre site ; gardez `novameet://**` dans les Redirect URLs.

### Apple Developer (99 $/an, compte requis)
1. Adhérer à l'Apple Developer Program.
2. L'identifiant de l'app est `app.rork.vfshalqd7dzrrfyc7qzi1`. Il peut rester tel quel ; s'il doit changer, le faire **avant** la première publication (ex. `com.votredomaine.novameet`).
3. Activer **Sign in with Apple** sur cet App ID (fait automatiquement par Rork lors de la préparation TestFlight).
4. Supabase → Authentication → Providers → Apple : le Client ID doit être l'identifiant de l'app (déjà réglé).

### Google (facultatif)
1. Google Cloud Console → identifiants OAuth « iOS » et « Web ».
2. Supabase → Providers → Google : Client ID et Secret (saisis directement dans Supabase).
3. Les boutons apparaîtront automatiquement dans l'app une fois activés. Pour revenir dans l'app après connexion, le schéma `novameet://` devra être enregistré dans l'app (petite modification à faire).

### Facebook (facultatif)
1. developers.facebook.com → créer une app, produit « Facebook Login ».
2. Supabase → Providers → Facebook : App ID et App Secret.
3. Même remarque sur le schéma `novameet://`.

### Politique de confidentialité et support
- Publier deux pages web (confidentialité, support avec e-mail de contact). Le texte de `ios-novameet/NovaMeet/Profile/LegalView.swift` peut servir de base.
- Mettre la vraie adresse de contact dans la section « Contact » de `LegalView.swift`.

### App Store Connect
- Créer la fiche de l'app (nom, sous-titre, description, mots-clés, catégorie Réseaux sociaux).
- Classification d'âge : contenu généré par les utilisateurs → 17+ (ou selon le questionnaire).
- Confidentialité de l'app (« étiquette ») : e-mail, nom, identifiant, photos/vidéos, contenu utilisateur, localisation approximative (ville) — liés à l'utilisateur, non utilisés pour le suivi. Cohérent avec `PrivacyInfo.xcprivacy`.
- Captures iPhone 6,9" (et iPad si conservé).
- Compte de démonstration, URL de confidentialité, URL de support.
- Chiffrement : déjà déclaré « non exempté = NON » dans le projet (`ITSAppUsesNonExemptEncryption = NO`).

---

## 5. Préparer et envoyer sur TestFlight (avec votre autorisation)

Dans Rork, écrivez « Publie sur TestFlight ». Rork va : connecter votre compte App Store Connect (session Apple), créer le certificat, créer l'app, activer Sign in with Apple, compiler en **Release signé** et envoyer le build. Aucune publication publique n'est faite sans validation séparée.

Réglages actuels vérifiés :
- Bundle ID `app.rork.vfshalqd7dzrrfyc7qzi1` ; version `1.0.0` (build 1) ; iOS 18.0 minimum.
- Signature automatique ; équipe attribuée lors de l'envoi.
- Entitlement Sign in with Apple présent.
- Icône d'app présente ; écran de lancement généré.
- Permissions : uniquement `NSPhotoLibraryAddUsageDescription` (enregistrement de médias). La sélection de photos utilise le sélecteur système, sans autorisation.
- Manifeste de confidentialité `PrivacyInfo.xcprivacy`.
- Orientation iPhone : portrait.

---

## 6. Récupérer et exporter le code source

- Tout le code est sauvegardé automatiquement par Rork dans le dépôt Git du projet à chaque tour.
- Dans l'éditeur Rork : menu du projet → **Télécharger / Exporter le code** (archive ZIP), ou connecter GitHub pour pousser le dépôt.
- Ouvrir `ios-novameet/NovaMeet.xcodeproj` dans Xcode 16+ sur Mac ; choisir votre équipe dans Signing & Capabilities ; lancer sur iPhone.
- Backend : projet Supabase `konpsvqdyqrbmcfefabu`. Les migrations et fonctions sont dans `backend/`.

### Fichiers importants
- `ios-novameet/NovaMeet/Core/AppSession.swift` — connexion, inscription, Apple, mot de passe oublié, suppression de compte.
- `ios-novameet/NovaMeet/Core/API.swift` — toutes les requêtes base de données.
- `ios-novameet/NovaMeet/Core/PrivateMedia.swift`, `Core/Media.swift` — médias privés (URL signées), envois.
- `ios-novameet/NovaMeet/Core/Supa.swift`, `Core/Models.swift` — client Supabase (clé publique uniquement), modèles.
- `ios-novameet/NovaMeet/App/RootView.swift` — onglets et badges temps réel.
- `ios-novameet/NovaMeet/Messages/ChatView.swift` — messagerie temps réel, accusés de lecture.
- `ios-novameet/NovaMeet/Auth/` — écrans de connexion, inscription, récupération.
- `ios-novameet/NovaMeet/Profile/SettingsView.swift`, `LegalView.swift` — réglages, bloqués, suppression, textes légaux.
- `ios-novameet/NovaMeet/PrivacyInfo.xcprivacy`, `NovaMeet.entitlements`, `NovaMeet.xcodeproj/project.pbxproj`.
- `backend/migrations-audit/01…05` — migrations de sécurité appliquées.
- `backend/functions/delete-account/index.ts` — suppression complète d'un compte.
- `backend/tests/` — tests réels, tests de sécurité, contrôle du déploiement.
- `backend/scripts/configure-smtp.sh`, `apply-email-templates.sh`, `sql.sh` — scripts de configuration.
- `backend/email-templates/` — e-mails en français.
- `backend/backups/2026-11-08/` — sauvegardes de la configuration avant modifications.
- `.rork/DESIGN.md` — charte graphique et décisions.

### Rappels techniques
- Les URL signées des médias sont valables 1 h (lien porteur).
- Après suppression d'un compte, sa session déjà ouverte reste techniquement valide jusqu'à son expiration (1 h max), mais ne donne plus accès à aucune donnée.
- Mot de passe : 8 caractères minimum imposés par l'app (6 côté serveur).

---

## 7. Roadmap future (non développé)

- **Match** : cartes à balayer amicales et écran « C'est un Match ! ».
- **Appels audio et vidéo** (WebRTC).
- **Messages vocaux**.
- **LIVE** (bouton visible, marqué « Bientôt »).
- **NovaWorld** (écran d'aperçu « Bientôt disponible »).
- **Notifications push** (APNs) — aujourd'hui les notifications sont dans l'app uniquement.
- Connexion Google et Facebook (configuration + schéma d'URL).
- Lien de récupération ouvrant directement l'app (schéma `novameet://`).

## Identité visuelle et intro (2026-11-08)
- Logo officiel : `ios-novameet/brand/novameet-logo-official.jpg` ; calques découpés par `brand/make_brand_assets.py` (`brand_mark`, `brand_emblem`, `brand_crown`, `brand_wordmark`, `brand_tagline`).
- Icône d'app sans texte : `AppIcon.appiconset/icon.png` (ancienne icône sauvegardée : `brand/legacy-app-icon-backup.png`).
- Intro animée SwiftUI au lancement à froid (environ 4 s, touchez pour passer, version courte si « Réduire les animations ») : `NovaMeet/Intro/NovaIntroView.swift`.
- Signature sonore originale de 3 s, synthétisée par `brand/make_intro_sound.py` → `NovaMeet/Resources/novameet_intro.m4a`. Session audio « ambient » : respecte le mode silencieux et ne coupe pas la musique.
- Réglage « Son de démarrage » dans Réglages › Expérience (activé par défaut).
- À tester sur iPhone réel : rendu de l'animation, synchronisation du son, mode silencieux.

## Préparation App Store (2026-11-08)
- Site officiel vérifié (HTTP 200) : accueil, assistance.html, confidentialite.html, suppression-compte.html. Liens centralisés dans `NovaMeet/Core/NovaLinks.swift`.
- Réglages › « Aide et contact » : site, assistance, politique de confidentialité, e-mails support / privacy / contact. Liens Aide, Confidentialité et Site officiel sur l'écran de connexion.
- Politique de confidentialité intégrée mise à jour (éditeur, stockage privé des médias, droits RGPD, contacts).
- App iPhone uniquement (`TARGETED_DEVICE_FAMILY = 1`). Build 2 envoyé sur App Store Connect (TestFlight).
- Compte de démonstration App Review : `review.demo@novameet.app` (mot de passe communiqué hors dépôt), recréable avec `backend/scripts/create_review_demo.ts`.
- Reste à faire avant la soumission : fiche App Store (description, mots-clés, URL d'assistance et de confidentialité, captures iPhone), prix gratuit, déclaration de confidentialité App Store, coordonnées de contact App Review, tests sur iPhone réel.

## Build 3 — réponse au rejet 4.3(a) (14/11/2026)
- Détail des changements et des vérifications : `docs/AUDIT_4_3.md` section 7.
- Fiche App Store (fr-FR et en-US) mise à jour : sous-titres, descriptions
  (`docs/appstore/description_*.txt`), mots-clés, URL marketing, texte promotionnel.
- Gratuit, disponible dans les 175 pays et les futurs pays.
- Notes de validation : `docs/appstore/review_notes.txt` (identifiants démo saisis dans App Store Connect).
- Réponse au Resolution Center : `docs/appstore/resolution_center.md`.
- Point bloquant : le nom « NovaMeet » est déjà utilisé par une autre fiche du compte
  (`com.zola.novameet`, 1.0 rejetée en août). À supprimer ou renommer par l'utilisatrice.
- Reste à faire : envoi du build 3, soumission (après accord).
