import Foundation

/// Décision d'accès aux écrans d'administration, isolée de LocalAuthentication et de SwiftUI
/// pour être testable sans appareil. Aucune règle ici ne dépend de la double authentification :
/// seule la protection facultative par présence utilisateur (Face ID / code iPhone) entre en jeu,
/// et le rôle OWNER reste la condition d'entrée.
nonisolated enum OwnerAccessPolicy {
    enum Decision: Equatable {
        /// Le contenu est accessible.
        case allowed
        /// Protection activée : il faut le déverrouillage Face ID / code de l'iPhone.
        case askUserPresence
        /// Protection activée mais aucun moyen local disponible (ni Face ID ni code).
        case userPresenceUnavailable
        /// Zone réservée au rôle OWNER.
        case forbidden
    }

    /// Décision pure, testable sans appareil.
    static func decide(isOwner: Bool, protectionEnabled: Bool, userPresenceAvailable: Bool,
                       unlocked: Bool) -> Decision {
        guard isOwner else { return .forbidden }
        guard protectionEnabled else { return .allowed }
        if unlocked { return .allowed }
        return userPresenceAvailable ? .askUserPresence : .userPresenceUnavailable
    }
}
