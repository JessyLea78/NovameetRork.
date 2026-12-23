import Foundation

/// Durable on-device Story reply drafts, isolated per signed-in account.
///
/// The app sandbox and iOS file protection protect these files at rest. This remains the
/// offline-first fallback; server synchronization is handled by API and private Storage/RLS.
@MainActor
enum StoryReplyDraftStore {
    private static let directoryName = "StoryReplyDrafts"

    private static func directoryURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(directoryName, isDirectory: true)
    }

    private static func fileURL(for accountId: UUID) -> URL? {
        directoryURL()?.appendingPathComponent("\(accountId.uuidString.lowercased()).json")
    }

    private static func audioFileURL(accountId: UUID, storyId: UUID) -> URL? {
        directoryURL()?.appendingPathComponent("\(accountId.uuidString.lowercased())-\(storyId.uuidString.lowercased()).m4a")
    }

    private static func ensureDirectory() throws {
        guard let directory = directoryURL() else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
    }

    static func load(accountId: UUID) -> [UUID: String] {
        guard let url = fileURL(for: accountId),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return raw.reduce(into: [:]) { result, entry in
            guard let storyId = UUID(uuidString: entry.key), !entry.value.isEmpty else { return }
            result[storyId] = entry.value
        }
    }

    static func save(_ drafts: [UUID: String], accountId: UUID) {
        guard let url = fileURL(for: accountId) else { return }
        let raw = Dictionary(uniqueKeysWithValues: drafts.compactMap { id, text in
            text.isEmpty ? nil : (id.uuidString.lowercased(), text)
        })
        do {
            try ensureDirectory()
            if raw.isEmpty {
                try? FileManager.default.removeItem(at: url)
                return
            }
            let data = try JSONEncoder().encode(raw)
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: url.path
            )
        } catch {
            print("[NovaMeet] Story reply draft persistence failed: \(error)")
        }
    }

    static func audioURL(accountId: UUID, storyId: UUID) -> URL? {
        guard let url = audioFileURL(accountId: accountId, storyId: storyId),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    static func saveAudio(_ source: URL, accountId: UUID, storyId: UUID) {
        guard let destination = audioFileURL(accountId: accountId, storyId: storyId) else { return }
        do {
            try ensureDirectory()
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: destination.path
            )
        } catch {
            print("[NovaMeet] Story audio draft persistence failed: \(error)")
        }
    }

    static func saveAudio(_ data: Data, accountId: UUID, storyId: UUID) {
        guard let destination = audioFileURL(accountId: accountId, storyId: storyId) else { return }
        do {
            try ensureDirectory()
            try data.write(to: destination, options: .atomic)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: destination.path
            )
        } catch {
            print("[NovaMeet] Downloaded Story audio draft persistence failed: \(error)")
        }
    }

    static func removeAudio(accountId: UUID, storyId: UUID) {
        guard let url = audioFileURL(accountId: accountId, storyId: storyId) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
