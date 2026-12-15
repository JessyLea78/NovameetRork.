import SwiftUI

struct LegalView: View {
    let doc: LegalDoc
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        switch doc {
        case .privacy: "Confidentialité"
        case .terms: "Conditions d'utilisation"
        }
    }

    private var sections: [(String, String)] {
        switch doc {
        case .privacy: Self.privacy
        case .terms: Self.terms
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Dernière mise à jour : 23 novembre 2026")
                    .font(.footnote).foregroundStyle(Nova.secondary)
                ForEach(sections, id: \.0) { s in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(s.0).font(.headline).foregroundStyle(.white)
                        Text(s.1).font(.body).foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(NovaBackground(intensity: 0.4))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
    }

    static let privacy: [(String, String)] = [
        ("Qui sommes-nous", "NovaMeet est un réseau social de rencontres amicales et de partage, édité par Jess Zola Gamma (SIREN 108608969), 12 Square Henri Wallon, 78190 Trappes, France. Cette politique explique quelles données nous collectons et comment elles sont utilisées. La version complète est publiée sur jessylea78.github.io/novameet-site/confidentialite.html."),
        ("Données collectées", "• Compte : e-mail, mot de passe (chiffré), pseudo, prénom, nom, date de naissance (pour vérifier l'âge minimum de 16 ans).\n• Profil : photo, bannière, bio, pays, ville, langue et fuseau horaire détecté automatiquement.\n• Contenus : publications, stories, vidéos, commentaires, messages privés (texte, photos et vidéos envoyées depuis la galerie ou l'appareil photo, avec leur miniature et leur durée), j'aime, enregistrements et abonnements.\n• Appels vocaux et vidéo : uniquement les métadonnées (qui appelle qui, date, durée, statut : répondu, manqué, refusé). Le son et l'image ne sont jamais enregistrés ni stockés : ils circulent chiffrés (DTLS-SRTP) directement entre les deux téléphones, ou via un serveur relais qui ne peut pas les lire. Les données techniques de connexion sont effacées à la fin de l'appel.\n• Notifications : un identifiant de notification de votre appareil (jeton Apple), supprimé à la déconnexion ou à la suppression du compte.\n• NovaGames : vos meilleurs scores (affichés dans les classements Monde et Amis), vos parties en ligne de 2 à 4 joueurs (participants, coups joués, scores, résultat ; les éléments cachés comme les cartes du Memory, les mains de cartes et de dominos ou la bonne réponse du Quiz restent sur le serveur et sont supprimés avec la partie) et les invitations à jouer envoyées ou reçues. Les parties en solo ou à deux sur le même téléphone restent sur l'appareil, seul votre meilleur score solo est envoyé.\n• Game Center (facultatif) : seulement si vous l'activez dans NovaGames, vos meilleurs scores et vos succès sont aussi envoyés à Game Center d'Apple, sous votre profil Game Center. Votre compte NovaMeet reste indépendant.\n• Préférences de sons : vos choix de sons de notification, pour que les notifications respectent vos réglages.\n• Micro et caméra : utilisés seulement pendant un appel que vous passez ou acceptez, ou quand vous ouvrez l'appareil photo d'une conversation ou d'une story pour prendre une photo ou filmer une vidéo, après votre autorisation. Les filtres, effets visage, textes et autocollants sont appliqués sur votre téléphone ; aucune image n'est analysée sur nos serveurs. Rien n'est envoyé avant que vous touchiez « Envoyer » ou « Publier ».\n• Localisation (facultative) : seulement si vous ajoutez votre ville à une story. Votre position est convertie en nom de ville sur le téléphone ; seule la ville est publiée, jamais votre position précise.\n• Sécurité : signalements et blocages."),
        ("Présence et saisie", "• En ligne : quand l'app est ouverte, NovaMeet note seulement que vous êtes actif en ce moment. Un point vert s'affiche pour vos amis et les personnes avec qui vous avez une conversation, jamais pour un compte bloqué. Aucun historique n'est conservé : l'information est remplacée à chaque passage et disparaît dès que vous quittez l'app. Vous pouvez masquer votre statut dans Réglages.\n• « En train d'écrire » : un signal éphémère est envoyé aux membres de la conversation pendant que vous écrivez. Le texte tapé n'est jamais transmis avant l'envoi, et rien n'est enregistré."),
        ("Stories : musique et sons personnels", "La bibliothèque musicale contient uniquement des créations originales NovaMeet. Si vous enregistrez votre voix (seulement quand vous appuyez sur Enregistrer) ou importez un fichier audio, ce son est stocké dans votre espace privé et n'est visible que par vous dans « Mes sons ». Il n'est entendu par les autres que dans une story que vous publiez avec ce son, selon la visibilité de la story. Vous pouvez supprimer un son à tout moment ; il est alors retiré des stories qui l'utilisent."),
        ("Filtres et visage", "Les filtres beauté et les effets qui suivent le visage sont calculés uniquement sur votre iPhone (frameworks Apple Vision et Core Image). Aucune donnée du visage, aucune mesure biométrique et aucune image de la caméra n'est envoyée à NovaMeet ; seule la photo ou la vidéo que vous choisissez de publier est envoyée. Vos filtres favoris restent sur l'appareil."),
        ("Favoris et partage", "Vos publications enregistrées en favori ne sont visibles que par vous. Partager une publication envoie un lien ; la personne qui l'ouvre ne voit le contenu que si elle y a déjà accès (publication publique, ou réservée aux amis et elle est votre amie). Les publications privées ne peuvent pas être partagées. La page web d'un lien n'affiche que les publications publiques de comptes publics."),
        ("Utilisation", "Vos données servent uniquement à faire fonctionner NovaMeet : afficher votre profil, diffuser vos contenus, acheminer vos messages et vos appels, vous notifier et assurer la modération. Nous ne vendons pas vos données et n'affichons pas de publicité ciblée."),
        ("Visibilité", "Votre profil, vos publications publiques et votre localisation (si vous l'affichez) sont visibles des autres membres. Les contenus « Amis » ne sont visibles que par vos amis (abonnements mutuels), les publications « Privé » uniquement par vous, et un compte privé réserve vos contenus à vos amis. Les photos et vidéos sont stockées dans un espace privé et affichées par des liens temporaires ; celles d'une conversation ne sont accessibles qu'aux membres de cette conversation. Vous choisissez pour chaque publication si elle apparaît aussi sur votre profil."),
        ("Hébergement", "Les données sont hébergées par notre prestataire d'infrastructure Supabase. Les échanges entre l'app et le serveur sont chiffrés (HTTPS). Les notifications passent par le service Apple Push Notification. Pour les appels, un serveur relais (TURN) peut acheminer le flux déjà chiffré quand une connexion directe est impossible."),
        ("Vos droits", "Vous pouvez modifier votre profil à tout moment et supprimer définitivement votre compte depuis Profil › Réglages › Supprimer mon compte. La suppression est immédiate : votre compte, vos contenus, vos messages et vos fichiers sont effacés. Vous pouvez aussi exercer vos droits (accès, rectification, effacement) en écrivant à novameet.privacy@gmail.com ; réponse sous 30 jours. Vous pouvez saisir la CNIL."),
        ("Conservation", "Les données sont conservées tant que votre compte existe. Les stories expirent après 24 heures. L'historique des appels (métadonnées) est conservé tant que votre compte existe et effacé avec lui. Les invitations à jouer expirent après 10 minutes ; vos parties, scores et invitations sont effacés avec votre compte."),
        ("Contact", "Données personnelles : novameet.privacy@gmail.com\nAssistance : novameet.support@gmail.com\nContact général : novameet.contact@gmail.com\nSite officiel : jessylea78.github.io/novameet-site"),
    ]

    static let terms: [(String, String)] = [
        ("Acceptation", "En créant un compte, vous acceptez ces conditions. NovaMeet est réservé aux personnes âgées d'au moins 16 ans."),
        ("Votre compte", "Vous êtes responsable de la confidentialité de votre mot de passe et des activités réalisées avec votre compte. Les informations fournies doivent être exactes."),
        ("Contenus interdits", "Sont interdits : contenus sexuels explicites, violence, harcèlement, discours haineux, usurpation d'identité, arnaques, spam, contenus illégaux ou portant atteinte aux droits d'autrui. Tout contenu impliquant des mineurs de manière inappropriée est strictement interdit et signalé aux autorités."),
        ("Modération", "Chaque publication et chaque profil peut être signalé, et chaque membre peut être bloqué. Nous examinons les signalements et pouvons retirer un contenu ou suspendre un compte qui enfreint ces règles."),
        ("Appels", "Vous pouvez appeler une personne qui vous suit ou qui vous a déjà écrit. Pour éviter le harcèlement, les appels sont limités (au plus 3 appels sans réponse vers la même personne en 10 minutes) et bloquer quelqu'un coupe immédiatement tout appel en cours et empêche tout nouvel appel. Les appels ne sont jamais enregistrés par NovaMeet. Enregistrer une personne sans son accord est interdit."),
        ("NovaGames", "Les jeux sont gratuits, sans achat ni mise d'argent. Vous pouvez inviter à une partie en ligne (jusqu'à 3 amis selon le jeu) une personne qui vous suit ou qui vous a déjà écrit. Pour éviter le harcèlement, les invitations sont limitées (au plus 10 en 10 minutes) et expirent après 10 minutes. Bloquer quelqu'un met fin aux parties en cours avec cette personne et empêche toute nouvelle invitation. Quitter une partie en ligne compte comme un abandon ; à 3 ou 4 joueurs, la partie continue sans vous. Un joueur inactif plus d'une minute à son tour peut être exclu par les autres. Votre pseudo et vos meilleurs scores sont visibles dans les classements. Toute triche ou manipulation des scores peut entraîner leur suppression."),
        ("Vos contenus", "Vous restez propriétaire de ce que vous publiez. Vous accordez à NovaMeet une licence limitée pour l'héberger et l'afficher dans l'app, selon la visibilité choisie."),
        ("Disponibilité", "Certaines fonctionnalités (LIVE, NovaWorld) sont annoncées mais pas encore disponibles. Le service peut évoluer ou être interrompu temporairement."),
        ("Résiliation", "Vous pouvez supprimer votre compte à tout moment depuis les réglages."),
        ("Contact", "Signalements et assistance : novameet.support@gmail.com\nContact général : novameet.contact@gmail.com"),
    ]
}
