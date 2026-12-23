import Foundation

/// Règle de saisie d'une réponse à une story, alignée sur la contrainte SQL
/// `length(btrim(body)) between 1 and 500` de la migration 46.
/// Isolée du réseau et de l'interface pour être testable sans simulateur.
nonisolated enum StoryPhotoDurationPolicy {
    static let choices: [Double] = [0, 5, 10, 15]

    static func normalized(_ value: Double?) -> Double {
        min(max(value ?? 5, 0), 15)
    }

    static func isManual(kind: String, duration: Double) -> Bool {
        kind == "photo" && duration == 0
    }
}

nonisolated enum StoryReplyDraftStoragePath {
    static func isOwnerPath(_ path: String, userId: UUID) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 3
            && parts[0].lowercased() == userId.uuidString.lowercased()
            && parts[1] == "story-drafts"
            && !parts[2].isEmpty
            && !parts[2].contains("..")
    }

    static func isOwnedDMPath(_ path: String, userId: UUID, conversationId: UUID) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 4
            && parts[0].lowercased() == userId.uuidString.lowercased()
            && parts[1] == "dm"
            && parts[2].lowercased() == conversationId.uuidString.lowercased()
            && !parts[3].isEmpty
            && !parts[3].contains("..")
    }
}

nonisolated enum StoryReplyDeduplication {
    /// Collapses only a close, exact Story-linked copy; legitimate repeated replies remain visible.
    static func legacyOnly(_ replies: [StoryReply], messages: [Message], tolerance: TimeInterval = 120) -> [StoryReply] {
        replies.filter { reply in
            !messages.contains { message in
                guard message.storyId == reply.storyId,
                      message.senderId == reply.userId,
                      message.body.trimmingCharacters(in: .whitespacesAndNewlines) == reply.body.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
                return abs(message.createdAt.timeIntervalSince(reply.createdAt)) <= tolerance
            }
        }
    }
}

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
