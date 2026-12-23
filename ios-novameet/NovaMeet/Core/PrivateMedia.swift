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
    var isSupabaseStorageReference: Bool { Self.storageURLParts(publicURL) != nil }

    /// Builds a reference from current columns or a legacy Storage URL. Expired signed URLs
    /// still carry the bucket/object path, so private objects can be re-signed without making
    /// the bucket public or changing any stored row.
    private static func storageURLParts(_ url: String?) -> (bucket: String, path: String)? {
        guard let url, let parsed = URL(string: url) else { return nil }
        let parts = parsed.path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
        guard let storage = parts.firstIndex(of: "storage"),
              parts.dropFirst(storage + 1).prefix(2).elementsEqual(["v1", "object"]),
              parts.count > storage + 4 else { return nil }
        let bucketIndex = storage + 4 // storage/v1/object/{public|sign|authenticated}/<bucket>/<path>
        guard bucketIndex < parts.count else { return nil }
        let bucket = parts[bucketIndex]
        let objectPath = parts.dropFirst(bucketIndex + 1).joined(separator: "/")
        guard (bucket == "media" || bucket == "private-media"),
              !objectPath.isEmpty, !objectPath.split(separator: "/").contains("..") else { return nil }
        return (bucket, objectPath)
    }

    static func legacy(bucket: String?, path: String?, url: String?) -> MediaRef? {
        let encoded = storageURLParts(url)
        if let path, !path.isEmpty {
            // A signed legacy URL is authoritative when old rows have a stale/default bucket.
            return MediaRef(bucket: encoded?.bucket ?? bucket ?? "media", path: path, publicURL: url)
        }
        guard let url, let parsed = URL(string: url) else { return nil }
        guard let encoded else { return MediaRef(bucket: bucket ?? "media", path: nil, publicURL: url) }
        // A legacy row's defaulted media_bucket may not match the bucket encoded by its URL.
        let resolvedBucket = encoded.bucket
        let objectPath = encoded.path
        if resolvedBucket == "private-media" {
            return MediaRef(bucket: resolvedBucket, path: objectPath, publicURL: url)
        }
        // Preserve the extracted object path for public Storage URLs too. A stored signed
        // URL can expire even when its bucket is public; MediaURLStore can regenerate it.
        return MediaRef(bucket: resolvedBucket, path: objectPath, publicURL: url)
    }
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
        if !ref.isPrivate {
            if let s = ref.publicURL, let url = URL(string: s) {
                // Regenerate only Supabase Storage links; preserve legitimate external/CDN URLs.
                if ref.isSupabaseStorageReference, let path = ref.path {
                    return try Supa.client.storage.from(ref.bucket).getPublicURL(path: path)
                }
                return url
            }
            if let path = ref.path {
                return try Supa.client.storage.from(ref.bucket).getPublicURL(path: path)
            }
            throw NovaError("Média introuvable.")
        }
        guard let path = ref.path else {
            if let s = ref.publicURL, let url = URL(string: s) { return url }
            throw NovaError("Média introuvable.")
        }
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
