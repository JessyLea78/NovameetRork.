import Foundation
import UIKit
import CoreMedia

/// Music and timing chosen in the story editor, handed to the next `publish` call.
struct StoryExtras: Equatable {
    var music: StoryMusicChoice?
    var originalVolume: Double = 1
    var photoSeconds: Double = 5
    /// Video trim in seconds (start, end); nil keeps the whole clip.
    var trim: ClosedRange<Double>?
}

/// Uploads a confirmed story (photo or video) to private storage and inserts its row.
/// Shared so the Home stories row and the Create sheet show the same progress.
@Observable
@MainActor
final class StoryPublisher {
    static let shared = StoryPublisher()
    var uploading = false
    /// Set by the editor right before it hands the draft over; read once and cleared by `publish`.
    var pendingExtras: StoryExtras?

    func publish(_ draft: DMDraft, visibility: String, userId: UUID?, toast: ToastCenter) async {
        let extras = pendingExtras ?? StoryExtras()
        pendingExtras = nil
        guard let uid = userId, !uploading else { return }
        MiniNovaCoach.shared.request(.firstStory)
        uploading = true
        defer { uploading = false }
        var temp: URL?
        do {
            let up: MediaService.Uploaded
            let kind: String
            switch draft {
            case .photo(let image):
                up = try await MediaService.uploadImage(image, isPrivate: true)
                kind = "photo"
            case .video(let url):
                let range = extras.trim.map {
                    CMTimeRange(start: CMTime(seconds: $0.lowerBound, preferredTimescale: 600),
                                end: CMTime(seconds: $0.upperBound, preferredTimescale: 600))
                }
                let prepared = try await DMMediaPrep.prepareVideo(url, range: range)
                temp = prepared.file
                if prepared.duration > 60.5 { throw NovaError("Vidéo trop longue : 60 secondes maximum pour une story.") }
                up = try await MediaService.uploadVideo(at: prepared.file, isPrivate: true)
                kind = "video"
                if url.path.hasPrefix(FileManager.default.temporaryDirectory.path) { try? FileManager.default.removeItem(at: url) }
            case .audio:
                throw NovaError("Un message vocal ne peut pas être publié en story.")
            }
            do {
                var insert = StoryInsert(userId: uid, mediaPath: up.path, mediaBucket: up.bucket, kind: kind, visibility: visibility)
                if let m = extras.music {
                    insert.musicUrl = m.url
                    insert.musicPath = m.path
                    insert.musicTitle = String(m.title.prefix(80))
                    insert.musicStart = max(0, m.start)
                    insert.musicVolume = min(max(m.volume, 0), 1)
                    if kind == "video" { insert.originalVolume = min(max(extras.originalVolume, 0), 1) }
                }
                if kind == "photo", extras.music != nil || extras.photoSeconds != 5 {
                    insert.photoDisplaySeconds = StoryPhotoDurationPolicy.normalized(extras.photoSeconds)
                }
                try await API.addStory(insert)
            } catch {
                await MediaService.remove(MediaRef(bucket: up.bucket, path: up.path, publicURL: nil))
                throw error
            }
            Haptics.success()
            toast.show(visibility == "friends" ? "Story publiée pour vos amis (24 h)." : "Story publiée pour 24 h.")
            NotificationCenter.default.post(name: .novaContentPublished, object: nil)
        } catch {
            toast.error(error)
        }
        if let temp { try? FileManager.default.removeItem(at: temp) }
    }
}
