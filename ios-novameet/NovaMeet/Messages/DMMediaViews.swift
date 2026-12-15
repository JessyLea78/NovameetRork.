import SwiftUI
import AVKit
import AVFoundation

/// Review a photo or video before it leaves the phone: retake/change, cancel or send.
struct MediaReviewView: View {
    let draft: DMDraft
    let retakeTitle: String
    var onRetake: () -> Void
    var onCancel: () -> Void
    var onSend: () -> Void

    @State private var player: AVPlayer?
    @State private var duration: Double?
    @State private var looper: Any?
    @SwiftUI.Environment(\SwiftUI.EnvironmentValues.scenePhase) private var scenePhase

    private var tooLong: Bool { (duration ?? 0) > DMMediaPrep.maxDuration + 0.5 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content.ignoresSafeArea(edges: .horizontal)
            VStack {
                HStack {
                    Button { stopPlayback(); onCancel() } label: {
                        Text("Annuler").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(.black.opacity(0.5), in: Capsule())
                    }
                    Spacer()
                    if draft.isVideo, let duration {
                        Label(String.clock(duration), systemImage: "video.fill")
                            .font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.black.opacity(0.5), in: Capsule())
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8)
                Spacer()
                if tooLong {
                    Text("Vidéo trop longue : 3 minutes maximum.")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Nova.danger.opacity(0.85), in: Capsule())
                        .padding(.bottom, 10)
                }
                HStack(spacing: 12) {
                    Button { stopPlayback(); onRetake() } label: {
                        Label(retakeTitle, systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .glass(26)
                    }
                    .buttonStyle(PressableStyle())
                    GradientButton(title: "Envoyer", enabled: !tooLong) {
                        stopPlayback()
                        onSend()
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
            }
        }
        .task {
            guard case .video(let url) = draft else { return }
            duration = await DMMediaPrep.duration(of: url)
            // The view may already be dismissed (fast cancel): never start an orphan player.
            guard !Task.isCancelled else { return }
            MediaAudio.preparePlayback()
            let p = AVPlayer(url: url)
            looper = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak p] _ in
                guard let p else { return }
                MainActor.assumeIsolated {
                    guard MediaAudio.activePlayer === p else { return }
                    p.seek(to: .zero); p.play()
                }
            }
            player = p
            MediaAudio.register(p)
            p.play()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stopPlayback() }
        }
        .onDisappear { stopPlayback() }
    }

    /// Pause + detach the item + drop the end-of-clip observer, then release the session.
    private func stopPlayback() {
        if let looper { NotificationCenter.default.removeObserver(looper) }
        looper = nil
        MediaAudio.stopPlayer(player)
        player = nil
    }

    @ViewBuilder
    private var content: some View {
        switch draft {
        case .photo(let image):
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .video:
            if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView().tint(.white)
            }
        case .audio(_, let duration):
            VStack(spacing: 14) {
                Image(systemName: "waveform").font(.system(size: 54)).foregroundStyle(Nova.cyan)
                Text("Message vocal · \(String.clock(duration))").font(.headline).foregroundStyle(.white)
                Text("Il sera envoyé tel quel à votre correspondant.").font(.subheadline).foregroundStyle(Nova.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A video message: poster + play button; plays inline with sound, expandable to full screen.
struct DMVideoBubble: View {
    let message: Message

    @State private var player: AVPlayer?
    @State private var loading = false
    @State private var failed = false
    @State private var fullScreen = false
    /// Bumped on disappear: an async `start()` finishing afterwards must not play orphaned.
    @State private var loadGeneration = 0
    @SwiftUI.Environment(\SwiftUI.EnvironmentValues.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black
            if let player {
                VideoPlayer(player: player)
            } else {
                if let thumb = message.thumb {
                    MediaImage(ref: thumb)
                } else {
                    LinearGradient(colors: [Nova.blue.opacity(0.4), Nova.violet.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                Color.black.opacity(0.18)
                if loading {
                    ProgressView().tint(.white).frame(width: 62, height: 62).glass(31)
                } else if failed {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(.white)
                        Text("Toucher pour réessayer").font(.caption.weight(.semibold)).foregroundStyle(.white)
                    }
                    .padding(12).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Image(systemName: "play.fill").font(.system(size: 24)).foregroundStyle(.white)
                        .frame(width: 62, height: 62).glass(31, glow: true)
                }
                VStack {
                    Spacer()
                    HStack {
                        Label(message.mediaDuration.map(String.clock) ?? "Vidéo", systemImage: "video.fill")
                            .font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.black.opacity(0.55), in: Capsule())
                        Spacer()
                    }
                    .padding(8)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if player != nil {
                Button { player?.pause(); fullScreen = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white).frame(width: 30, height: 30).background(.black.opacity(0.55), in: Circle())
                }
                .padding(8)
                .accessibilityLabel("Plein écran")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if player == nil { start() } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Vidéo" + (message.mediaDuration.map { ", " + String.clock($0) } ?? ""))
        .accessibilityAddTraits(.isButton)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stopPlayback() }
        }
        .onDisappear { stopPlayback() }
        .fullScreenCover(isPresented: $fullScreen) {
            DMVideoFullScreen(player: player)
        }
    }

    private func start() {
        guard let ref = message.media, !loading else { return }
        loading = true
        failed = false
        loadGeneration += 1
        let generation = loadGeneration
        Task { @MainActor in
            defer { loading = false }
            do {
                let url = try await MediaURLStore.shared.url(for: ref)
                // Left the conversation while resolving the URL: do not start playback.
                guard generation == loadGeneration, player == nil else { return }
                MediaAudio.preparePlayback()
                let p = AVPlayer(url: url)
                p.isMuted = false
                player = p
                MediaAudio.register(p)
                p.play()
                Haptics.tap()
            } catch {
                guard generation == loadGeneration else { return }
                MediaURLStore.shared.forget(ref)
                failed = true
                print("[NovaMeet] DM video open failed: \(error)")
            }
        }
    }

    private func stopPlayback() {
        loadGeneration += 1
        loading = false
        MediaAudio.stopPlayer(player)
        player = nil
    }
}

private struct DMVideoFullScreen: View {
    let player: AVPlayer?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.black.opacity(0.55), in: Circle())
            }
            .padding(16)
            .accessibilityLabel("Fermer")
        }
        .onAppear {
            if let player { MediaAudio.register(player); player.play() }
        }
        .onDisappear { player?.pause() }
    }
}

/// Local bubble for a photo/video still being compressed or uploaded, with retry and cancel.
struct PendingMediaBubble: View {
    let item: DMOutbox.Item
    var onRetry: () -> Void
    var onCancel: () -> Void

    private var failedMessage: String? { if case .failed(let m) = item.stage { m } else { nil } }

    var body: some View {
        HStack {
            Spacer(minLength: 60)
            VStack(alignment: .trailing, spacing: 6) {
                ZStack {
                    Nova.surface
                    if let img = item.preview {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: 220, height: 260).clipped()
                    } else {
                        Image(systemName: item.draft.isAudio ? "waveform" : (item.draft.isVideo ? "video.fill" : "photo")).font(.title).foregroundStyle(Nova.secondary)
                    }
                    Color.black.opacity(failedMessage == nil ? 0.45 : 0.6)
                    if let failedMessage {
                        VStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(Nova.pink)
                            Text(failedMessage).font(.caption.weight(.semibold)).foregroundStyle(.white)
                                .multilineTextAlignment(.center).padding(.horizontal, 12)
                            HStack(spacing: 8) {
                                Button(action: onRetry) {
                                    Label("Réessayer", systemImage: "arrow.clockwise").font(.caption.weight(.bold))
                                        .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Nova.gradient, in: Capsule())
                                }
                                Button(action: onCancel) {
                                    Text("Annuler").font(.caption.weight(.bold)).foregroundStyle(.white)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(.white.opacity(0.15), in: Capsule())
                                }
                            }
                            .buttonStyle(PressableStyle())
                        }
                    } else {
                        VStack(spacing: 10) {
                            ZStack {
                                Circle().stroke(.white.opacity(0.2), lineWidth: 4)
                                if item.stage == .preparing && item.progress == 0 {
                                    ProgressView().tint(.white)
                                } else {
                                    Circle().trim(from: 0, to: max(0.02, item.progress))
                                        .stroke(Nova.cyan, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                        .animation(.linear(duration: 0.2), value: item.progress)
                                }
                                Button(action: onCancel) {
                                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                }
                                .opacity(item.stage == .preparing && item.progress == 0 ? 0 : 1)
                                .accessibilityLabel("Annuler l'envoi")
                            }
                            .frame(width: 52, height: 52)
                            Text(label).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                            if item.stage == .preparing && item.progress == 0 {
                                Button("Annuler", action: onCancel).font(.caption.weight(.bold)).foregroundStyle(Nova.secondary)
                            }
                        }
                    }
                }
                .frame(width: 220, height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(failedMessage == nil ? Nova.cyan.opacity(0.35) : Nova.pink.opacity(0.6), lineWidth: 1))
            }
        }
        .padding(.horizontal, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var label: String {
        switch item.stage {
        case .preparing: item.draft.isVideo ? "Compression…" : (item.draft.isAudio ? "Préparation du vocal…" : "Préparation…")
        case .uploading: "Envoi \(Int((item.progress * 100).rounded())) %"
        case .failed: ""
        }
    }
}

/// A received/sent voice message: play-pause, waveform progress and remaining time. No autoplay.
struct VoiceMessageBubble: View {
    let message: Message
    let mine: Bool

    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var current: Double = 0
    @State private var loading = false
    @State private var failed = false
    /// Bumped on disappear: a late async load must not start an orphaned voice player.
    @State private var loadGeneration = 0
    @SwiftUI.Environment(\SwiftUI.EnvironmentValues.scenePhase) private var scenePhase

    private var total: Double { player?.duration ?? message.mediaDuration ?? 0 }
    private var progress: Double { total > 0 ? min(1, current / total) : 0 }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                ZStack {
                    if loading { ProgressView().tint(.white) } else {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 38, height: 38).background(Nova.cyan.opacity(0.85), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause" : "Écouter le message vocal")
            VStack(alignment: .leading, spacing: 3) {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: 5)
                    Capsule().fill(.white).frame(width: max(5, 150 * progress), height: 5)
                }
                .frame(width: 150)
                Text(failed ? "Indisponible" : "\(String.clock(playing || current > 0 ? current : total)) / \(String.clock(total))")
                    .font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(Nova.secondary)
            }
            Image(systemName: "waveform").foregroundStyle(Nova.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(mine ? AnyShapeStyle(LinearGradient(colors: [Nova.blue, Nova.violet], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color.white.opacity(0.09)), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stopPlayback() }
        }
        .onDisappear { stopPlayback() }
        .task(id: playing) {
            while playing {
                try? await Task.sleep(for: .milliseconds(120))
                guard let p = player else { break }
                current = p.currentTime
                if !p.isPlaying { playing = false; current = 0; break }
            }
        }
    }

    private func stopPlayback() {
        loadGeneration += 1
        loading = false
        MediaAudio.stopAudioPlayer(player)
        player = nil
        playing = false
        current = 0
    }

    private func toggle() {
        if let p = player {
            if p.isPlaying { p.pause(); playing = false } else {
                // Resuming a voice message pauses any playing video (single audible slot).
                MediaAudio.registerAudio(p)
                p.play(); playing = true
            }
            return
        }
        guard let ref = message.media, !loading else { return }
        loading = true; failed = false
        loadGeneration += 1
        let generation = loadGeneration
        Task { @MainActor in
            defer { loading = false }
            do {
                let url = try await MediaURLStore.shared.url(for: ref)
                guard generation == loadGeneration, player == nil else { return }
                MediaAudio.preparePlayback()
                let p = try AVAudioPlayer(contentsOf: url)
                p.prepareToPlay()
                player = p
                current = 0
                MediaAudio.registerAudio(p)
                p.play()
                playing = true
                Haptics.tap()
            } catch {
                guard generation == loadGeneration else { return }
                if let ref = message.media { MediaURLStore.shared.forget(ref) }
                failed = true
                print("[NovaMeet] voice message open failed: \(error)")
            }
        }
    }
}
