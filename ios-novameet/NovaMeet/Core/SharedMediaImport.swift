import Foundation
import UIKit

/// Reads exactly one file staged by NovaMeet's Share Extension. The original
/// item in the source app is never edited or deleted; only NovaMeet's temporary
/// copy and manifest are consumed.
enum SharedMediaImport {
    private struct Manifest: Decodable {
        let filename: String
        let kind: String
    }

    private static let appGroup = "group.app.rork.vfshalqd7dzrrfyc7qzi1"

    static func consume() throws -> ComposeDraft? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw NovaError("L’espace de partage NovaMeet n’est pas disponible sur cet appareil.")
        }
        let manifestURL = container.appendingPathComponent("pending-share.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else { return nil }
        let manifestData = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(Manifest.self, from: manifestData)
        guard !manifest.filename.contains("/"), !manifest.filename.contains(".."),
              manifest.kind == "photo" || manifest.kind == "video" else {
            throw NovaError("Le média partagé n’a pas un format valide.")
        }
        let source = container.appendingPathComponent(manifest.filename, isDirectory: false)
        guard source.standardizedFileURL.path.hasPrefix(container.standardizedFileURL.path + "/") else {
            throw NovaError("Le chemin du média partagé n’est pas valide.")
        }
        let ext = source.pathExtension.isEmpty ? (manifest.kind == "video" ? "mov" : "jpg") : source.pathExtension
        let local = FileManager.default.temporaryDirectory
            .appendingPathComponent("NovaMeet-Share-\(UUID().uuidString).\(ext)")
        try FileManager.default.copyItem(at: source, to: local)
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: manifestURL)

        if manifest.kind == "video" {
            return ComposeDraft(kind: .video, videoURL: local)
        }
        guard let image = UIImage(contentsOfFile: local.path) else {
            try? FileManager.default.removeItem(at: local)
            throw NovaError("NovaMeet n’a pas pu ouvrir l’image partagée.")
        }
        return ComposeDraft(kind: .photo, image: image)
    }
}
