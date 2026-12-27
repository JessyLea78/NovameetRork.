import Foundation

/// Distingue « le serveur ne connaît pas encore cet objet » d'une vraie panne.
///
/// Détecte les RPC/table absentes afin que le client n'essaie jamais un chemin de secours
/// non équivalent. En particulier, une invitation par profil ne retombe pas sur un jeton
/// partageable ou un DM si la RPC cible n'est pas installée. Logique pure, testable sans simulateur.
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

    static func errorDetails(_ error: Error) -> String {
        let localized = (error as? LocalizedError)?.errorDescription ?? ""
        return "\(String(describing: error)) \(localized)"
    }

    /// Narrow compatibility fallback for one known optional column only. Permission/RLS
    /// errors (including 403) are never treated as missing schema and are never bypassed.
    static func isMissingColumn(_ message: String, column: String) -> Bool {
        let text = message.lowercased()
        guard text.contains(column.lowercased()) else { return false }
        return text.contains("schema cache") || text.contains("42703") || text.contains("column") && text.contains("does not exist")
    }

    /// Message affiché une seule fois, puis la commande disparaît.
    static let replyUnavailableMessage =
        "Les réponses aux stories seront disponibles dans une prochaine mise à jour."
    static let inviteUnavailableMessage =
        "Les invitations par profil ne sont pas configurées côté serveur. Aucune invitation n’a été créée."
}
