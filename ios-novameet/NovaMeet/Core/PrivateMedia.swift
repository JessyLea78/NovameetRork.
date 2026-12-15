import Foundation
import SwiftUI
import Supabase

/// Where a piece of media lives. Post, story and DM media are in the private bucket and are
/// only readable through short-lived signed URLs; the database decides who may sign them.
nonisolated struct MediaRef: Hashable, Sendable {
    let bucket: String
    let path: String?
    let publicURL: String?

    var isPrivate: Bool { bucket == "private-media" }
    var isEmpty: Bool { path == nil && publicURL == nil }
}

/// Resolves media references into playable / displayable URLs, caching signed URLs.
@MainActor
final class MediaURLStore {
    static let shared = MediaURLStore()

    private struct Entry { let url: URL; let expires: Date }
    private var cache: [String: Entry] = [:]
    private var inFlight: [String: Task<URL, Error>] = [:]
    private let lifetime = 3600

    func url(for ref: MediaRef) async throws -> URL {
        if !ref.isPrivate || ref.path == nil {
            guard let s = ref.publicURL, let url = URL(string: s) else { throw NovaError("Média introuvable.") }
            return url
        }
        let path = ref.path!
        let key = ref.bucket + "/" + path
        if let hit = cache[key], hit.expires > Date() { return hit.url }
        if let running = inFlight[key] { return try await running.value }
        let bucket = ref.bucket
        let seconds = lifetime
        let task = Task<URL, Error> {
            try await Supa.client.storage.from(bucket).createSignedURL(path: path, expiresIn: seconds)
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let url = try await task.value
        // Refresh 10 minutes before the server-side expiry.
        cache[key] = Entry(url: url, expires: Date().addingTimeInterval(TimeInterval(seconds - 600)))
        return url
    }

    func forget(_ ref: MediaRef) {
        guard let path = ref.path else { return }
        cache[ref.bucket + "/" + path] = nil
    }
}

/// Resolves a `MediaRef` then renders content with the final URL.
/// While resolving shows the surface colour; on failure (no access / deleted) shows a lock state.
struct ResolvedMedia<Content: View>: View {
    let ref: MediaRef?
    @ViewBuilder var content: (URL) -> Content

    @State private var url: URL?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let url {
                content(url)
            } else if failed {
                ZStack {
                    Nova.surface
                    Image(systemName: "lock.fill").font(.title3).foregroundStyle(Nova.secondary)
                }
                .accessibilityLabel("Média indisponible")
            } else {
                ZStack { Nova.surface; ProgressView().tint(Nova.secondary) }
            }
        }
        .task(id: ref) {
            url = nil
            failed = false
            guard let ref, !ref.isEmpty else { failed = true; return }
            do { url = try await MediaURLStore.shared.url(for: ref) } catch {
                if !Task.isCancelled { failed = true }
                print("[NovaMeet] media resolve failed: \(error)")
            }
        }
    }
}

/// Image for a post / story / DM, public or private.
/// `fit: true` shows the whole picture over neutral bands (posts, stories, messages, full screen);
/// the default fill is kept for small grid thumbnails.
struct MediaImage: View {
    let ref: MediaRef?
    var fit: Bool = false
    var bands: Color = .black
    var body: some View {
        ResolvedMedia(ref: ref) { url in
            if fit {
                ZStack { bands; RemoteImage(url: url, contentMode: .fit) { bands } }
            } else {
                RemoteImage(url: url)
            }
        }
    }
}
