import AVFoundation
import SwiftUI
import UIKit

/// Miniature (poster) d'une vidéo distante.
///
/// Le fil d'actualité affichait un `AVPlayer` vide avant le premier appui : les vidéos
/// apparaissaient donc comme de grands carrés noirs. Le poster est maintenant extrait de
/// la vidéo elle-même (`AVAssetImageGenerator`, image à 0,1 s puis à 0 s en secours),
/// conservé sur disque sous une clé stable (`VideoThumbnailKey`), et affiché avant toute
/// lecture. Le cadrage de la vidéo est conservé (`appliesPreferredTrackTransform` +
/// `scaledToFill` dans le cadre déjà défini par la publication).
@MainActor
@Observable
final class VideoPosterStore {
    static let shared = VideoPosterStore()

    private var memory: [String: UIImage] = [:]
    private var running: [String: Task<UIImage?, Never>] = [:]
    private static let folderName = "video-posters"

    /// Une miniature déjà connue, utilisable immédiatement (aucun clignotement).
    func cached(_ url: URL) -> UIImage? { memory[VideoThumbnailKey.fileName(for: url)] }

    /// Miniature prête : mémoire, puis disque, puis extraction depuis la vidéo.
    /// Renvoie nil si la vidéo ne peut pas être lue (l'appelant affiche alors le visuel de
    /// remplacement : dégradé + icône, jamais un carré noir).
    func poster(for url: URL) async -> UIImage? {
        let name = VideoThumbnailKey.fileName(for: url)
        if let hit = memory[name] { return hit }
        if let inFlight = running[name] { return await inFlight.value }

        let folder = Self.folder()
        let task = Task<UIImage?, Never> {
            let file = folder.appendingPathComponent(name)
            let exists = FileManager.default.fileExists(atPath: file.path)
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            let size = (attributes?[.size] as? NSNumber)?.intValue
            let generatedAt = attributes?[.modificationDate] as? Date
            if !VideoThumbnailKey.needsRefresh(fileExists: exists, fileSize: size, generatedAt: generatedAt),
               let data = try? Data(contentsOf: file), let cached = UIImage(data: data) {
                return cached
            }
            guard let image = await Self.extract(from: url) else { return nil }
            if let jpeg = image.jpegData(compressionQuality: 0.82) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? jpeg.write(to: file, options: .atomic)
            }
            return image
        }
        running[name] = task
        let image = await task.value
        running[name] = nil
        if let image { memory[name] = image }
        return image
    }

    /// Vide le cache disque et mémoire (Réglages → « Vider le cache des miniatures »).
    func clear() async {
        memory.removeAll()
        try? FileManager.default.removeItem(at: Self.folder())
    }

    private nonisolated static func folder() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    /// Extraction de la première image exploitable de la vidéo, à la taille maximale
    /// fixée par `VideoThumbnailKey.maxPixelSize` (les vidéos peuvent être longues).
    private nonisolated static func extract(from url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: VideoThumbnailKey.maxPixelSize,
                                      height: VideoThumbnailKey.maxPixelSize)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        // 0,1 s évite les toutes premières images parfois noires ; 0 s sert de secours.
        for seconds in [0.1, 0.0] {
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            if let cg = try? await generator.image(at: time).image {
                return UIImage(cgImage: cg)
            }
        }
        return nil
    }
}

/// Le visuel affiché à la place d'une vidéo avant sa lecture : la miniature si elle a pu
/// être extraite, sinon un dégradé avec l'icône vidéo. Jamais de carré noir vide.
struct VideoPosterImage: View {
    let url: URL
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Nova.violet.opacity(0.55), Nova.cyan.opacity(0.30), Color.black],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else if failed {
                VStack(spacing: 8) {
                    Image(systemName: "video.fill")
                        .font(.system(size: 30, weight: .semibold))
                    Text("Vidéo")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white.opacity(0.75))
            } else {
                ProgressView().tint(.white.opacity(0.8))
            }
        }
        .clipped()
        .task(id: url) {
            if let known = VideoPosterStore.shared.cached(url) {
                image = known
                return
            }
            let loaded = await VideoPosterStore.shared.poster(for: url)
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            failed = loaded == nil
        }
        .accessibilityHidden(image == nil)
    }
}
