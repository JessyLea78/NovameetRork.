import Foundation

/// Requête de recherche d'un profil à inviter (lot 4) : nom, prénom ou identifiant.
/// Isolée du réseau et de l'interface pour être testable sans simulateur.
/// La recherche elle-même réutilise `API.searchProfiles`, qui interroge déjà
/// `username`, `display_name`, `first_name` et `last_name` côté serveur.
nonisolated struct InviteSearchQuery: Equatable {
    static let minLength = 2
    private(set) var text: String

    init(_ raw: String) { text = raw }

    /// Texte réellement envoyé : bords retirés, `@` initial enlevé (on cherche
    /// un identifiant, pas un caractère), espaces internes conservés pour « Jean Dupont ».
    var normalized: String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("@") { value.removeFirst() }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSearch: Bool { normalized.count >= Self.minLength }

    /// nil si la recherche est possible, sinon la raison lisible à afficher.
    var validationMessage: String? {
        canSearch ? nil : "Saisissez au moins \(Self.minLength) caractères (nom ou identifiant)."
    }

    /// Libellé lisible d'un profil, sans jamais afficher de vide.
    static func label(for displayName: String?, username: String) -> String {
        let name = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "@\(username)" : "\(name) · @\(username)"
    }
}
