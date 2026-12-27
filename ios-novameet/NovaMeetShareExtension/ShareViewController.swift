import UIKit
import UniformTypeIdentifiers

/// Receives one image or movie from another app and stages a private copy in
/// the shared container. iOS does not support share extensions launching their
/// containing app; NovaMeet consumes the staged item on its next foreground launch.
final class ShareViewController: UIViewController {
    private let appGroup = "group.app.rork.vfshalqd7dzrrfyc7qzi1"
    private var hasStarted = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true
        Task { await receiveAndOpenApp() }
    }

    @MainActor
    private func receiveAndOpenApp() async {
        guard let context = extensionContext,
              let item = context.inputItems.first as? NSExtensionItem,
              let provider = item.attachments?.first(where: { provider in
                  provider.registeredTypeIdentifiers.contains { identifier in
                      guard let type = UTType(identifier) else { return false }
                      return type.conforms(to: .movie) || type.conforms(to: .image)
                  }
              }) else {
            finish(message: "Aucun média compatible n’a été partagé.")
            return
        }
        let supported = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        let type = supported.first { $0.conforms(to: .movie) } ?? supported.first { $0.conforms(to: .image) }
        guard let type, let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            finish(message: "NovaMeet ne peut pas accéder au média partagé.")
            return
        }

        do {
            let kind = type.conforms(to: .movie) ? "video" : "photo"
            let staged = try await stage(provider: provider, type: type, in: container)
            let manifest = SharedMediaManifest(filename: staged.lastPathComponent, kind: kind)
            let manifestURL = container.appendingPathComponent("pending-share.json")
            try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)

            // Share extensions cannot reliably foreground their host app on iOS.
            // Finish through the supported extension API; the host app imports the
            // App Group item on its next launch/resume and opens the composer.
            let alert = UIAlertController(
                title: "Média prêt dans NovaMeet",
                message: "Ouvrez NovaMeet pour choisir Story ou publication.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "Terminer", style: .default) { _ in
                context.completeRequest(returningItems: nil)
            })
            present(alert, animated: true)
        } catch {
            finish(message: "Le média n’a pas pu être importé. Réessayez depuis l’application source.")
        }
    }

    private func stage(provider: NSItemProvider, type: UTType, in container: URL) async throws -> URL {
        let identifier = type.identifier
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: identifier) { source, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let source else {
                    continuation.resume(throwing: CocoaError(.fileReadUnknown))
                    return
                }
                do {
                    let ext = type.preferredFilenameExtension ?? (type.conforms(to: .movie) ? "mov" : "jpg")
                    let destination = container.appendingPathComponent("share-\(UUID().uuidString.lowercased()).\(ext)")
                    try FileManager.default.copyItem(at: source, to: destination)
                    continuation.resume(returning: destination)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    @MainActor
    private func finish(message: String) {
        let alert = UIAlertController(title: "NovaMeet", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        })
        present(alert, animated: true)
    }
}

struct SharedMediaManifest: Codable {
    let filename: String
    let kind: String
}
