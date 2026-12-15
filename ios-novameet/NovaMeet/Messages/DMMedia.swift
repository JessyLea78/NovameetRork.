import Foundation
import SwiftUI
import UIKit
import AVFoundation
import Supabase

/// A photo or video the user chose (gallery or camera) and is about to send in a conversation.
enum DMDraft {
    case photo(UIImage)
    /// A local video file owned by the app (temporary directory).
    case video(URL)
    /// A voice message (m4a AAC) with its recorded duration in seconds.
    case audio(URL, Double)

    var isVideo: Bool { if case .video = self { true } else { false } }
    var isAudio: Bool { if case .audio = self { true } else { false } }
}

/// Identifiable wrapper so a draft can drive a full-screen review.
struct DMReview: Identifiable {
    let id = UUID()
    let draft: DMDraft
    let fromCamera: Bool
}

/// A video compressed for messaging, with its poster frame.
nonisolated struct PreparedVideo: Sendable {
    let file: URL
    let thumbJPEG: Data
    let duration: Double
    let bytes: Int
}

nonisolated enum DMMediaPrep {
    static let maxDuration: Double = 180
    static let maxBytes = 95 * 1024 * 1024

    static func duration(of url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let d = try? await asset.load(.duration) else { return nil }
        let s = d.seconds
        return s.isFinite ? s : nil
    }

    static func thumbnail(of url: URL, maxSide: CGFloat = 720) async throws -> UIImage {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: maxSide, height: maxSide)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        let (cg, _) = try await gen.image(at: CMTime(seconds: 0.1, preferredTimescale: 600))
        return UIImage(cgImage: cg)
    }

    /// Balanced compression: H.264 MP4 at 720p (540p fallback if still too heavy), optimised for streaming.
    /// `range` keeps only that part of the clip (story trimming); nil keeps the whole video.
    static func prepareVideo(_ source: URL, range: CMTimeRange? = nil) async throws -> PreparedVideo {
        let asset = AVURLAsset(url: source)
        let full = (try? await asset.load(.duration).seconds) ?? 0
        guard full.isFinite, full > 0 else { throw NovaError("Impossible de lire cette vidéo.") }
        var trim: CMTimeRange?
        if let range, range.isValid, !range.isEmpty {
            let s = max(0, range.start.seconds)
            let e = min(full, range.end.seconds)
            if e - s >= 0.5, s > 0.05 || e < full - 0.05 {
                trim = CMTimeRange(start: CMTime(seconds: s, preferredTimescale: 600), end: CMTime(seconds: e, preferredTimescale: 600))
            }
        }
        let seconds = trim.map { $0.duration.seconds } ?? full
        if seconds > maxDuration + 0.5 { throw NovaError("Vidéo trop longue : 3 minutes maximum.") }

        let thumb = try await thumbnail(of: source)
        guard let thumbData = thumb.jpegData(compressionQuality: 0.75) else { throw NovaError("Impossible de préparer l'aperçu.") }

        var lastError: Error = NovaError("Impossible de compresser la vidéo.")
        // Source 4K : on conserve 1080p ; sinon 720p comme avant.
        var presets = [AVAssetExportPreset1280x720, AVAssetExportPreset960x540]
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let size = try? await track.load(.naturalSize), max(size.width, size.height) >= 2000 {
            presets.insert(AVAssetExportPreset1920x1080, at: 0)
        }
        for preset in presets {
            try Task.checkCancellation()
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            session.shouldOptimizeForNetworkUse = true
            if let trim { session.timeRange = trim }
            // Strips location and other identifying metadata from gallery videos.
            session.metadataItemFilter = AVMetadataItemFilter.forSharing()
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("dm-\(UUID().uuidString).mp4")
            do {
                try await session.export(to: out, as: .mp4)
            } catch {
                lastError = error
                try? FileManager.default.removeItem(at: out)
                if error is CancellationError { throw error }
                continue
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
            if size > 0 && size <= maxBytes {
                return PreparedVideo(file: out, thumbJPEG: thumbData, duration: seconds, bytes: size)
            }
            try? FileManager.default.removeItem(at: out)
            lastError = NovaError("La vidéo reste trop lourde après compression. Choisissez un extrait plus court.")
        }
        throw lastError
    }
}

/// Reports upload progress for one URLSession task.
nonisolated final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    init(_ onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        onProgress(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}

extension MediaService {
    /// Uploads a local file into the caller's private DM folder with byte-level progress.
    /// Uses the Storage REST endpoint directly (the SDK upload has no progress callback);
    /// the same storage policies apply because the request carries the user's access token.
    static func uploadDMFile(_ file: URL, ext: String, contentType: String, conversation: UUID,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> Uploaded {
        let session = try await Supa.auth.session
        let uid = session.user.id.uuidString.lowercased()
        let path = "\(uid)/dm/\(conversation.uuidString.lowercased())/\(UUID().uuidString.lowercased()).\(ext)"
        let base = Config.EXPO_PUBLIC_SUPABASE_URL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/storage/v1/object/\(Supa.privateBucket)/\(path)") else {
            throw NovaError("Stockage indisponible.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(Config.EXPO_PUBLIC_SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.setValue("max-age=31536000", forHTTPHeaderField: "Cache-Control")
        req.setValue("false", forHTTPHeaderField: "x-upsert")

        let (data, response) = try await URLSession.shared.upload(for: req, fromFile: file, delegate: UploadProgressDelegate(progress))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            print("[NovaMeet] DM upload failed \(status): \(text)")
            if status == 413 || text.contains("exceeded") { throw NovaError("Fichier trop volumineux.") }
            if status == 401 || status == 403 { throw NovaError("Envoi refusé. Reconnectez-vous puis réessayez.") }
            throw NovaError("L'envoi du fichier a échoué. Réessayez.")
        }
        progress(1)
        return Uploaded(path: path, bucket: Supa.privateBucket, publicURL: nil)
    }
}

/// Media messages being prepared or uploaded, shown as local bubbles until the server has them.
@Observable
final class DMOutbox {
    enum Stage: Equatable {
        case preparing
        case uploading
        case failed(String)
    }

    struct Item: Identifiable {
        let id = UUID()
        let draft: DMDraft
        var preview: UIImage?
        var stage: Stage = .preparing
        var progress: Double = 0
        var prepared: PreparedVideo?
    }

    private(set) var items: [Item] = []
    private var tasks: [UUID: Task<Void, Never>] = [:]

    let conversationId: UUID
    var onSent: () async -> Void = {}

    init(conversationId: UUID) { self.conversationId = conversationId }

    func send(_ draft: DMDraft) {
        var item = Item(draft: draft)
        if case .photo(let img) = draft { item.preview = img }
        items.append(item)
        run(item.id)
    }

    func retry(_ id: UUID) {
        update(id) { $0.stage = .preparing; $0.progress = 0 }
        run(id)
    }

    func cancel(_ id: UUID) {
        tasks[id]?.cancel()
        tasks[id] = nil
        if let item = items.first(where: { $0.id == id }) { cleanup(item) }
        withAnimation(.spring(response: 0.3)) { items.removeAll { $0.id == id } }
    }

    func cancelAll() {
        for id in items.map(\.id) { cancel(id) }
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
    }

    private func cleanup(_ item: Item) {
        if let p = item.prepared { try? FileManager.default.removeItem(at: p.file) }
        if case .video(let url) = item.draft { try? FileManager.default.removeItem(at: url) }
        if case .audio(let url, _) = item.draft { try? FileManager.default.removeItem(at: url) }
    }

    private func run(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        let conv = conversationId
        tasks[id] = Task { [weak self] in
            var uploaded: [MediaRef] = []
            do {
                switch item.draft {
                case .photo(let image):
                    guard let data = MediaService.jpegData(from: image) else { throw NovaError("Impossible de préparer la photo.") }
                    let file = FileManager.default.temporaryDirectory.appendingPathComponent("dm-\(UUID().uuidString).jpg")
                    try data.write(to: file)
                    defer { try? FileManager.default.removeItem(at: file) }
                    self?.update(id) { $0.stage = .uploading }
                    let up = try await MediaService.uploadDMFile(file, ext: "jpg", contentType: "image/jpeg", conversation: conv) { p in
                        Task { @MainActor in self?.update(id) { $0.progress = p * 0.95 } }
                    }
                    uploaded.append(MediaRef(bucket: up.bucket, path: up.path, publicURL: nil))
                    try Task.checkCancellation()
                    try await API.send(conv, body: ChatView.photoBody, mediaPath: up.path, mediaBucket: up.bucket, mediaKind: "photo")

                case .audio(let source, let duration):
                    self?.update(id) { $0.stage = .uploading }
                    let up = try await MediaService.uploadDMFile(source, ext: "m4a", contentType: "audio/mp4", conversation: conv) { p in
                        Task { @MainActor in self?.update(id) { $0.progress = p * 0.95 } }
                    }
                    uploaded.append(MediaRef(bucket: up.bucket, path: up.path, publicURL: nil))
                    guard duration > 0, duration <= 600 else { throw NovaError("Message vocal invalide.") }
                    try Task.checkCancellation()
                    try await API.send(conv, body: ChatView.audioBody, mediaPath: up.path, mediaBucket: up.bucket,
                                       mediaKind: "audio", duration: (duration * 10).rounded() / 10)

                case .video(let source):
                    var prepared = item.prepared
                    if prepared == nil {
                        if item.preview == nil, let thumb = try? await DMMediaPrep.thumbnail(of: source, maxSide: 480) {
                            self?.update(id) { $0.preview = thumb }
                        }
                        let p = try await DMMediaPrep.prepareVideo(source)
                        prepared = p
                        self?.update(id) { $0.prepared = p; $0.progress = 0.1 }
                    }
                    guard let video = prepared else { throw NovaError("Impossible de préparer la vidéo.") }
                    try Task.checkCancellation()
                    self?.update(id) { $0.stage = .uploading }

                    let thumbFile = FileManager.default.temporaryDirectory.appendingPathComponent("dm-\(UUID().uuidString).jpg")
                    try video.thumbJPEG.write(to: thumbFile)
                    defer { try? FileManager.default.removeItem(at: thumbFile) }
                    let thumbUp = try await MediaService.uploadDMFile(thumbFile, ext: "jpg", contentType: "image/jpeg", conversation: conv) { _ in }
                    uploaded.append(MediaRef(bucket: thumbUp.bucket, path: thumbUp.path, publicURL: nil))

                    let up = try await MediaService.uploadDMFile(video.file, ext: "mp4", contentType: "video/mp4", conversation: conv) { p in
                        Task { @MainActor in self?.update(id) { $0.progress = 0.1 + p * 0.85 } }
                    }
                    uploaded.append(MediaRef(bucket: up.bucket, path: up.path, publicURL: nil))
                    try Task.checkCancellation()
                    try await API.send(conv, body: ChatView.videoBody, mediaPath: up.path, mediaBucket: up.bucket,
                                       mediaKind: "video", thumbPath: thumbUp.path, duration: (video.duration * 10).rounded() / 10)
                }
                API.notifyPush(conversation: conv)
                Haptics.tap()
                if let self, let done = self.items.first(where: { $0.id == id }) { self.cleanup(done) }
                await self?.onSent()
                withAnimation(.spring(response: 0.3)) { self?.items.removeAll { $0.id == id } }
                self?.tasks[id] = nil
            } catch {
                // Nothing references the uploaded files: remove them so storage holds no orphans.
                for ref in uploaded { await MediaService.remove(ref) }
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                print("[NovaMeet] DM media send failed: \(error)")
                Haptics.error()
                let message = (error as? NovaError)?.message ?? friendlyMessage(error)
                self?.update(id) { $0.stage = .failed(message); $0.progress = 0 }
                self?.tasks[id] = nil
            }
        }
    }
}

/// Back-compat shim over `MediaAudio` (Shared/MediaPlayback.swift) for existing call sites.
@MainActor
enum ChatAudio {
    /// After the camera/vocal flows: release the session instead of leaving `.playAndRecord`
    /// behind. The next sound (ambient UI sound or video) re-activates it in its own category.
    static func restoreAmbient(callActive: Bool) {
        guard !callActive else { return }
        MediaAudio.releasePlayback()
    }

    /// Video playback with sound, even with the silent switch on. Never touches a running
    /// call/LIVE — but unlike the previous implementation it *does* switch away from a
    /// `.playAndRecord` category merely left behind by the recorder/camera (that leftover
    /// routed gallery previews to the earpiece: the abnormal preview sound).
    static func preparePlayback() {
        MediaAudio.preparePlayback()
    }
}

extension String {
    /// "0:42" style duration.
    nonisolated static func clock(_ seconds: Double) -> String {
        let s = Swift.max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
