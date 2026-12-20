import Foundation

/// Distingue « le serveur ne connaît pas encore cet objet » d'une vraie panne.
///
/// Deux fonctions de cette version s'appuient sur des migrations qui ne sont pas
/// encore appliquées en production (`story_replies` pour la migration 46,
/// `create_founder_invitation_for_user` pour la 47). Tant qu'elles ne le sont pas,
/// l'app doit masquer la fonctionnalité au lieu d'afficher une erreur à chaque essai.
/// Logique pure, testable sans simulateur.
nonisolated enum ServerFeature {
    /// Codes PostgreSQL renvoyés quand un objet n'existe pas :
    /// `42P01` = table absente, `42883` = fonction absente.
    static let missingObjectCodes = ["42p01", "42883"]

    static func isMissingServerObject(_ message: String) -> Bool {
        let text = message.lowercased()
        if missingObjectCodes.contains(where: { text.contains($0) }) { return true }
        if text.contains("does not exist") { return true }
        if text.contains("n'existe pas") { return true }
        if text.contains("could not find the function") { return true }
        if text.contains("schema cache") { return true }
        return false
    }

    /// Message affiché une seule fois, puis la commande disparaît.
    static let replyUnavailableMessage =
        "Les réponses aux stories seront disponibles dans une prochaine mise à jour."
    static let inviteUnavailableMessage =
        "L'invitation par profil sera disponible dans une prochaine mise à jour."
}
