import Foundation

/// Limits for original-quality video uploads. Keep in sync with the reviewed
/// Storage bucket configuration before shipping a build that uses this ceiling.
enum MediaUploadPolicy {
    static let maxVideoBytes: Int64 = 250 * 1024 * 1024 // 250 MiB

    static func videoSizeError(fileSize: Int64, maximum: Int64 = maxVideoBytes) -> String? {
        guard fileSize >= 0, maximum > 0, fileSize > maximum else { return nil }
        let maximumMiB = maximum / (1024 * 1024)
        return "Cette vidéo dépasse la limite de \(maximumMiB) Mio. Choisissez un fichier plus petit. La qualité du fichier sélectionné n’a pas été réduite."
    }

    static func videoContentType(pathExtension: String) -> String {
        pathExtension.lowercased() == "mp4" ? "video/mp4" : "video/quicktime"
    }
}

struct StorageFileUploadError: LocalizedError {
    let statusCode: Int
    var errorDescription: String? {
        if statusCode == 413 {
            return "Storage refuse cette vidéo car elle dépasse la taille maximale autorisée par le serveur. Aucun fichier existant n’a été modifié."
        }
        if statusCode == 401 || statusCode == 403 {
            return "Storage n’a pas autorisé l’envoi de cette vidéo (HTTP \(statusCode)). Aucune publication existante n’a été modifiée."
        }
        return "L’envoi Storage a échoué (HTTP \(statusCode)). Réessayez; si le problème persiste, contactez le support."
    }
}

/// Safe diagnostics for a publish failure. Never includes request bodies, paths,
/// signed URLs, captions, or user identifiers.
enum PublishFailureDiagnostic {
    static func summary(stage: String, error: Error) -> String {
        let nsError = error as NSError
        let raw = String(describing: error).lowercased()
        let serverCode = ["42501", "23505", "23503", "23514", "42p01", "42703", "pgrst205", "pgrst202", "413"]
            .first { raw.contains($0) } ?? "unknown"
        let isRLS = raw.contains("row-level security") || serverCode == "42501"
        return "stage=\(stage) domain=\(nsError.domain) code=\(nsError.code) server=\(serverCode) rls=\(isRLS)"
    }
}
