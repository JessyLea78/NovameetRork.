import Foundation

/// Legacy note-marker parser retained only for compatibility/tests. This helper is no
/// longer used to create or deliver invitations; the OWNER path requires the dedicated
/// recipient-bound RPC and never falls back to a shareable token or direct message.
nonisolated enum FounderInviteTarget {
    static let markerPrefix = "[u:"
    static let markerSuffix = "]"
    /// Longueur maximale de la note côté serveur (`left(...,120)` dans les migrations 16 et 47).
    static let maxNoteLength = 120

    /// Note à écrire en base : marqueur de cible d'abord (pour qu'une troncature ne le
    /// coupe jamais), puis la note libre de l'OWNER.
    static func note(for userId: UUID, text: String?) -> String {
        let marker = markerPrefix + userId.uuidString.lowercased() + markerSuffix
        let human = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let combined = human.isEmpty ? marker : marker + " " + human
        return String(combined.prefix(maxNoteLength))
    }

    /// Relit une note d'invitation : identifiant visé (nil pour une invitation partageable)
    /// et note humaine, sans le marqueur.
    static func parse(_ note: String?) -> (userId: UUID?, text: String) {
        guard let note, !note.isEmpty else { return (nil, "") }
        guard note.hasPrefix(markerPrefix),
              let end = note.firstIndex(of: Character(markerSuffix)) else {
            return (nil, note.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let start = note.index(note.startIndex, offsetBy: markerPrefix.count)
        let raw = String(note[start..<end])
        let rest = String(note[note.index(after: end)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (UUID(uuidString: raw), rest)
    }

    /// Message privé envoyé à la personne invitée : le jeton y figure en clair, une seule
    /// fois, exactement comme sur l'écran de partage de l'OWNER.
    static func message(token: String, inviter: String?, note: String) -> String {
        let signature = inviter.map { " — \($0)" } ?? ""
        let line = note.isEmpty ? "" : "\n« \(note) »"
        return """
        Invitation fondateur NovaMeet\(signature)
        Votre place parmi les membres fondateurs est réservée. Ouvrez ce lien pour l'activer :
        novameet://founder-invite?token=\(token)
        Code d'invitation : \(token)\(line)
        """
    }
}
