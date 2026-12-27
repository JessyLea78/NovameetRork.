import Foundation
import SwiftUI
import UIKit
import PhotosUI
import Photos
import CoreTransferable
import UniformTypeIdentifiers
import Supabase

/// Uploads media. Avatars/banners go to the public `media` bucket; post, story and DM media go to
/// the private `private-media` bucket under `<uid>/<uuid>.<ext>` (or `<uid>/dm/<conversation>/...`).
enum MediaService {
    struct Uploaded: Sendable {
        let path: String
        let bucket: String
        /// Public URL, only for the public bucket.
        let publicURL: String?
        /// Convenience for public uploads (avatars, banners).
        var url: String { publicURL ?? "" }
    }

    static func jpegData(from image: UIImage, maxDimension: CGFloat = 2048, quality: CGFloat = 0.82) -> Data? {
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    static func upload(data: Data, ext: String, contentType: String, isPrivate: Bool = false, subfolder: String? = nil) async throws -> Uploaded {
        guard let uid = Supa.currentId else { throw NovaError("Session expirée. Reconnectez-vous.") }
        let bucket = isPrivate ? Supa.privateBucket : Supa.mediaBucket
        var folder = uid.uuidString.lowercased()
        if let subfolder { folder += "/" + subfolder }
        let path = "\(folder)/\(UUID().uuidString.lowercased()).\(ext)"
        try await Supa.client.storage.from(bucket).upload(
            path,
            data: data,
            options: FileOptions(cacheControl: "31536000", contentType: contentType, upsert: false)
        )
        if isPrivate { return Uploaded(path: path, bucket: bucket, publicURL: nil) }
        let url = try Supa.client.storage.from(bucket).getPublicURL(path: path)
        return Uploaded(path: path, bucket: bucket, publicURL: url.absoluteString)
    }

    static func uploadImage(_ image: UIImage, isPrivate: Bool = false, subfolder: String? = nil) async throws -> Uploaded {
        guard let data = jpegData(from: image) else { throw NovaError("Impossible de préparer l'image.") }
        return try await upload(data: data, ext: "jpg", contentType: "image/jpeg", isPrivate: isPrivate, subfolder: subfolder)
    }

    static func uploadVideo(at url: URL, isPrivate: Bool = false) async throws -> Uploaded {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let number = attributes[.size] as? NSNumber else { throw NovaError("Impossible de lire la taille de la vidéo.") }
        let size = number.int64Value
        if let message = MediaUploadPolicy.videoSizeError(fileSize: size) { throw NovaError(message) }

        let ext = url.pathExtension.lowercased().isEmpty ? "mov" : url.pathExtension.lowercased()
        let contentType = MediaUploadPolicy.videoContentType(pathExtension: ext)
        guard let uid = Supa.currentId else { throw NovaError("Session expirée. Reconnectez-vous.") }
        let bucket = isPrivate ? Supa.privateBucket : Supa.mediaBucket
        let path = "\(uid.uuidString.lowercased())/\(UUID().uuidString.lowercased()).\(ext)"
        try await uploadFile(at: url, bucket: bucket, path: path, contentType: contentType)
        if isPrivate { return Uploaded(path: path, bucket: bucket, publicURL: nil) }
        let publicURL = try Supa.client.storage.from(bucket).getPublicURL(path: path)
        return Uploaded(path: path, bucket: bucket, publicURL: publicURL.absoluteString)
    }

    /// Supabase Swift v2 accepts `Data` for Storage uploads, which buffers large
    /// clips in memory. Use URLSession's file-backed upload task instead; the same
    /// user's JWT and managed-identity header are forwarded to preserve Storage RLS.
    private static func uploadFile(at fileURL: URL, bucket: String, path: String, contentType: String) async throws {
        guard var components = URLComponents(string: Config.EXPO_PUBLIC_SUPABASE_URL) else {
            throw NovaError("Configuration Storage invalide.")
        }
        let basePath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let storagePath = "storage/v1/object/\(bucket)/\(path)"
        components.path = "/" + [basePath, storagePath].filter { !$0.isEmpty }.joined(separator: "/")
        guard let endpoint = components.url else { throw NovaError("Adresse Storage invalide.") }

        let token = try await Supa.auth.session.accessToken
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(Config.EXPO_PUBLIC_SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("31536000", forHTTPHeaderField: "Cache-Control")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        if let actingId = Supa.actingId {
            request.setValue(actingId.uuidString.lowercased(), forHTTPHeaderField: "x-nova-acting-as")
        }
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = 120
        sessionConfiguration.timeoutIntervalForResource = 30 * 60
        let fileUploadSession = URLSession(configuration: sessionConfiguration)
        defer { fileUploadSession.finishTasksAndInvalidate() }
        let (_, response) = try await fileUploadSession.upload(for: request, fromFile: fileURL)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw StorageFileUploadError(statusCode: status)
        }
    }

    /// Removal for privacy-sensitive delete flows. Unlike `remove`, this only reports success
    /// after Storage confirms the object deletion, so callers can keep the DB reference and offer retry.
    static func removeRequired(_ ref: MediaRef) async throws {
        guard let path = ref.path else { return }
        _ = try await Supa.client.storage.from(ref.bucket).remove(paths: [path])
        await MediaURLStore.shared.forget(ref)
    }

    /// Best-effort cleanup for rollback after a failed upload/insert.
    static func remove(_ ref: MediaRef) async {
        guard let path = ref.path else { return }
        _ = try? await Supa.client.storage.from(ref.bucket).remove(paths: [path])
        await MediaURLStore.shared.forget(ref)
    }
}

/// A picked video, copied into a temporary file the app owns.
struct PickedVideo: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedVideo(url: copy)
        }
    }
}

extension PhotosPickerItem {
    func loadUIImage() async throws -> UIImage {
        guard let data = try await loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            throw NovaError("Impossible de lire cette photo.")
        }
        return image
    }
}

/// Avatar chosen during sign-up, kept locally until the first authenticated session uploads it.
enum PendingAvatar {
    private static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("pending_avatar.jpg")
    }

    static func save(_ image: UIImage) {
        guard let data = MediaService.jpegData(from: image, maxDimension: 1024) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL)
    }

    static func clear() { try? FileManager.default.removeItem(at: fileURL) }

    static func uploadIfNeeded(session: AppSession) async {
        guard let data = try? Data(contentsOf: fileURL), let uid = session.userId else { return }
        guard session.profile?.avatarUrl == nil else { clear(); return }
        do {
            let up = try await MediaService.upload(data: data, ext: "jpg", contentType: "image/jpeg")
            try await Supa.client.from("profiles").update(AvatarUpdate(avatarUrl: up.url)).eq("id", value: uid.uuidString).execute()
            session.profile?.avatarUrl = up.url
            clear()
        } catch {
            print("[NovaMeet] pending avatar upload failed: \(error)")
        }
    }
}

/// Saves a remote photo or video into the user's photo library.
enum PhotoLibrarySaver {
    static func save(remote url: URL, isVideo: Bool) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NovaError("Autorisez NovaMeet à ajouter des éléments à vos Photos dans Réglages.")
        }
        let (tmp, _) = try await URLSession.shared.download(from: url)
        let ext = url.pathExtension.isEmpty ? (isVideo ? "mov" : "jpg") : url.pathExtension
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try FileManager.default.moveItem(at: tmp, to: local)
        try await PHPhotoLibrary.shared().performChanges {
            if isVideo {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: local)
            } else {
                PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: local)
            }
        }
    }
}
