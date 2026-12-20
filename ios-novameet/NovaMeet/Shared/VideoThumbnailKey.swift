import CryptoKit
import Foundation

/// Clé de cache d'une miniature vidéo, et règle de rafraîchissement.
/// Isolée du réseau et d'AVFoundation pour être testable sans simulateur :
/// c'est la seule partie de la génération de miniatures qui contient de la logique propre.
nonisolated enum VideoThumbnailKey {
    /// Durée de validité d'une miniature en cache.
    static let maxAge: TimeInterval = 60 * 60 * 24 * 7  // 7 jours
    /// Taille maximale d'une miniature stockée (les vidéos peuvent être longues).
    static let maxPixelSize = 640

    /// Nom de fichier stable pour une vidéo et une taille données.
    /// Deux URLs différentes produisent deux noms différents ; la même URL redonne le même nom.
    static func fileName(for url: URL, pixelSize: Int = maxPixelSize) -> String {
        let raw = "\(url.absoluteString)|\(pixelSize)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(40)) + "-\(pixelSize).jpg"
    }

    /// Une miniature en cache doit être régénérée si elle est absente, illisible, ou trop vieille.
    static func needsRefresh(fileExists: Bool, fileSize: Int?, generatedAt: Date?, now: Date = Date()) -> Bool {
        guard fileExists, let size = fileSize, size > 0, let generatedAt else { return true }
        return now.timeIntervalSince(generatedAt) > maxAge
    }
}
