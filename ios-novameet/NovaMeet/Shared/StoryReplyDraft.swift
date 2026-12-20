import Foundation

/// Règle de saisie d'une réponse à une story, alignée sur la contrainte SQL
/// `length(btrim(body)) between 1 and 500` de la migration 46.
/// Isolée du réseau et de l'interface pour être testable sans simulateur.
nonisolated struct StoryReplyDraft: Equatable {
    static let maxLength = 500
    private(set) var text: String

    init(_ raw: String) { text = raw }

    /// Texte normalisé tel qu'il sera envoyé : espaces de bord retirés, lignes vides supprimées.
    var normalized: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool { normalized.isEmpty }
    var isTooLong: Bool { normalized.count > Self.maxLength }
    var canSend: Bool { !isEmpty && !isTooLong }

    /// nil si l'envoi est possible, sinon la raison lisible à afficher.
    var validationMessage: String? {
        if isEmpty { return "Écrivez un message avant d'envoyer." }
        if isTooLong { return "Message trop long (\(normalized.count)/\(Self.maxLength) caractères)." }
        return nil
    }
}
