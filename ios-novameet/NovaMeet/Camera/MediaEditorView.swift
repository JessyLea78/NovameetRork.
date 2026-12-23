import SwiftUI
import AVKit
import AVFoundation
import UIKit

enum MediaEditorPurpose: Equatable {
    case message, story
}

/// Common editor after the camera or the gallery: filters, face effects, text and stickers.
/// Nothing leaves the phone until the user taps Send / Publish (and, for a story, confirms the audience).
struct MediaEditorView: View {
    let draft: DMDraft
    let initialLook: FilterLook
    let purpose: MediaEditorPurpose
    let retakeTitle: String
    var onRetake: () -> Void
    var onCancel: () -> Void
    var onFinish: (DMDraft, String?) -> Void

    @State private var look = FilterLook()
    @State private var elements: [StoryElement] = []
    @State private var basePhoto: UIImage?
    @State private var previewPhoto: UIImage?
    @State private var player: AVPlayer?
    @State private var looper: Any?
    @State private var mediaSize: CGSize = CGSize(width: 9, height: 16)
    @State private var duration: Double?
    @State private var canvasSize: CGSize = .zero
    @State private var showLooks = false
    @State private var showStickers = false
    @State private var showMention = false
    @State private var showPlace = false
    @State private var editing: EditingText?
    @State private var dragPoint: CGPoint?
    @State private var confirmPublish = false
    @State private var exporting = false
    @State private var errorText: String?
    // Story music & timing
    @State private var showMusicSheet = false
    @State private var showMusicPanel = false
    @State private var music: StoryMusicChoice?
    @State private var musicLength: Double = 30
    @State private var musicStart: Double = 0
    @State private var musicVolume: Double = 0.8
    @State private var originalVolume: Double = 1
    @State private var photoSeconds: Double = 5
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 0
    @State private var musicPlayer = StoryMusicPlayer()
    @State private var loopBox = LoopBox()
    @SwiftUI.Environment(\SwiftUI.EnvironmentValues.scenePhase) private var scenePhase
    @State private var wasPlayingBeforeBackground = false

    final class LoopBox { var start: Double = 0 }

    private var isStory: Bool { purpose == .story }
    private var clipLength: Double {
        if draft.isVideo { return isStory ? max(1, trimEnd - trimStart) : (duration ?? 0) }
        return photoSeconds == 0 ? max(1, musicLength - musicStart) : photoSeconds
    }
    private var musicPreviewKey: String {
        "\(music?.url ?? music?.path ?? "")|\(musicStart)|\(clipLength)"
    }

    struct EditingText: Identifiable {
        let id: UUID
        var text: String
        var style: StoryTextStyle
        var color: Int
        var isNew: Bool
    }

    private var maxDuration: Double { purpose == .story ? 60 : DMMediaPrep.maxDuration }
    private var tooLong: Bool {
        if isStory && draft.isVideo && trimEnd > 0 { return trimEnd - trimStart > maxDuration + 0.5 }
        return (duration ?? 0) > maxDuration + 0.5
    }
    private var overTrash: Bool {
        guard let p = dragPoint else { return false }
        return p.y > 0.86 && abs(p.x - 0.5) < 0.18
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                let fitted = fit(mediaSize, in: geo.size)
                canvas(size: fitted)
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    .onAppear { canvasSize = fitted }
                    .onChange(of: fitted) { _, s in canvasSize = s }
            }
            .padding(.top, 60).padding(.bottom, showLooks ? 196 : (showMusicPanel ? 92 + panelHeight : 92))
            .animation(.spring(response: 0.35), value: showLooks)
            .animation(.spring(response: 0.35), value: showMusicPanel)

            VStack(spacing: 0) {
                topBar
                Spacer()
                if let errorText {
                    Text(errorText).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Nova.danger.opacity(0.85), in: Capsule())
                        .padding(.horizontal, 20).padding(.bottom, 10)
                }
                if tooLong {
                    Text(purpose == .story ? "Vidéo trop longue : 60 secondes maximum pour une story." : "Vidéo trop longue : 3 minutes maximum.")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Nova.danger.opacity(0.85), in: Capsule())
                        .padding(.bottom, 10)
                }
                if showLooks {
                    LookStrip(look: $look)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if showMusicPanel && isStory {
                    StoryMusicPanel(music: music, trackLength: musicLength, isVideo: draft.isVideo,
                                    videoDuration: duration ?? 0,
                                    start: $musicStart, volume: $musicVolume, originalVolume: $originalVolume,
                                    photoSeconds: $photoSeconds, trimStart: $trimStart, trimEnd: $trimEnd,
                                    onChangeMusic: { showMusicSheet = true },
                                    onRemoveMusic: removeMusic)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                bottomBar
            }
            .opacity(dragPoint == nil ? 1 : 0)

            if dragPoint != nil {
                VStack {
                    Spacer()
                    Image(systemName: "trash.fill").font(.system(size: 22, weight: .bold))
                        .foregroundStyle(overTrash ? .white : Nova.danger)
                        .frame(width: overTrash ? 68 : 56, height: overTrash ? 68 : 56)
                        .background(overTrash ? Nova.danger : .black.opacity(0.55), in: Circle())
                        .animation(.spring(response: 0.25), value: overTrash)
                        .padding(.bottom, 36)
                }
                .allowsHitTesting(false)
            }

            if let editing {
                StoryTextEditor(
                    text: Binding(get: { self.editing?.text ?? "" }, set: { self.editing?.text = $0 }),
                    style: Binding(get: { self.editing?.style ?? .classic }, set: { self.editing?.style = $0 }),
                    colorIndex: Binding(get: { self.editing?.color ?? 0 }, set: { self.editing?.color = $0 }),
                    onDone: commitText,
                    onDelete: editing.isNew ? nil : {
                        elements.removeAll { $0.id == editing.id }
                        self.editing = nil
                    })
                .transition(.opacity)
            }

            if exporting {
                ZStack {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(Nova.cyan).scaleEffect(1.3)
                        Text(draft.isVideo ? "Préparation de la vidéo…" : "Préparation…")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    }
                    .padding(28).glass(22, glow: true)
                }
            }
        }
        .statusBarHidden()
        .task { await setup() }
        .task(id: look) { await refreshLook() }
        .task(id: musicPreviewKey) { await refreshMusicPreview() }
        .onChange(of: musicVolume) { _, v in musicPlayer.setVolume(v) }
        .onChange(of: originalVolume) { _, v in if music != nil { player?.volume = Float(v) } }
        .onChange(of: trimStart) { _, s in
            loopBox.start = s
            player?.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        .onChange(of: trimEnd) { _, e in
            if isStory, e > 0 { player?.currentItem?.forwardPlaybackEndTime = CMTime(seconds: e, preferredTimescale: 600) }
        }
        .sheet(isPresented: $showMusicSheet) {
            StoryMusicSheet { choice, length in
                showMusicSheet = false
                pickMusic(choice, length: length)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                wasPlayingBeforeBackground = player?.rate != 0 && player != nil
                player?.pause()
                musicPlayer.pause()
            } else if wasPlayingBeforeBackground {
                wasPlayingBeforeBackground = false
                if let player { MediaAudio.register(player); player.play() }
                musicPlayer.resume()
            }
        }
        .onDisappear {
            musicPlayer.stop()
            teardownPlayer()
        }
        .sheet(isPresented: $showStickers) {
            StoryStickerSheet { choice in
                showStickers = false
                switch choice {
                case .emoji(let e): add(.emoji(e))
                case .date: add(.date(Date()))
                case .mention: Task { try? await Task.sleep(for: .milliseconds(350)); showMention = true }
                case .place: Task { try? await Task.sleep(for: .milliseconds(350)); showPlace = true }
                }
            }
        }
        .sheet(isPresented: $showMention) {
            StoryMentionSheet { u in showMention = false; add(.mention(u)) }
        }
        .sheet(isPresented: $showPlace) {
            StoryPlaceSheet { c in showPlace = false; add(.place(c)) }
        }
        .confirmationDialog("Publier cette story ?", isPresented: $confirmPublish, titleVisibility: .visible) {
            Button("Publier pour tous") { Task { await finish(visibility: "public") } }
            Button("Publier pour mes amis") { Task { await finish(visibility: "friends") } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Elle restera visible 24 heures.")
        }
    }

    // MARK: Canvas

    @ViewBuilder
    private func canvas(size: CGSize) -> some View {
        ZStack {
            Color.black
            switch draft {
            case .photo:
                if let img = previewPhoto ?? basePhoto {
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: size.width, height: size.height).clipped()
                } else {
                    ProgressView().tint(.white)
                }
            case .video:
                if let player {
                    VideoPlayerLayer(player: player).allowsHitTesting(false)
                } else {
                    ProgressView().tint(.white)
                }
            case .audio: EmptyView()
            }
            ForEach($elements) { $el in
                EditableStoryElement(element: $el, canvas: size, onDragging: { p in
                    if (dragPoint == nil) != (p == nil) { Haptics.tap() }
                    dragPoint = p
                }, onDrop: { p in
                    if p.y > 0.86 && abs(p.x - 0.5) < 0.18 {
                        withAnimation(.easeOut(duration: 0.2)) { elements.removeAll { $0.id == el.id } }
                        Haptics.success()
                    }
                }, onTap: {
                    if case .text(let s, let st, let c) = el.kind {
                        editing = EditingText(id: el.id, text: s, style: st, color: c, isNew: false)
                    }
                }, onDelete: {
                    elements.removeAll { $0.id == el.id }
                })
            }
        }
        .coordinateSpace(name: "storyCanvas")
        .contentShape(Rectangle())
    }

    private func fit(_ media: CGSize, in box: CGSize) -> CGSize {
        guard media.width > 0, media.height > 0, box.width > 0, box.height > 0 else { return box }
        let s = min(box.width / media.width, box.height / media.height)
        return CGSize(width: floor(media.width * s), height: floor(media.height * s))
    }

    // MARK: Bars

    private func tool(_ icon: String, _ label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(active ? Nova.cyan : .white)
                .frame(width: 44, height: 44).background(.black.opacity(0.5), in: Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Text("Annuler").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 44)
                    .background(.black.opacity(0.5), in: Capsule())
            }
            if draft.isVideo, let duration {
                Text(String.clock(duration))
                    .font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.black.opacity(0.5), in: Capsule())
            }
            Spacer()
            tool("textformat", "Ajouter du texte") {
                editing = EditingText(id: UUID(), text: "", style: .classic, color: 0, isNew: true)
            }
            tool("face.smiling", "Autocollants, date, mention, lieu") { showStickers = true }
            if isStory {
                tool("music.note", music == nil ? "Ajouter une musique" : "Réglages de la musique", active: music != nil) {
                    if music == nil { showMusicSheet = true } else {
                        withAnimation(.spring(response: 0.3)) { showLooks = false; showMusicPanel.toggle() }
                    }
                }
                if !draft.isVideo {
                    tool("timer", "Durée de la story photo", active: showMusicPanel) {
                        withAnimation(.spring(response: 0.3)) { showLooks = false; showMusicPanel.toggle() }
                    }
                } else if music == nil {
                    tool("timeline.selection", "Découper la vidéo", active: showMusicPanel) {
                        withAnimation(.spring(response: 0.3)) { showLooks = false; showMusicPanel.toggle() }
                    }
                }
            }
            tool("camera.filters", "Filtres et effets", active: showLooks || !look.isIdentity) {
                withAnimation(.spring(response: 0.3)) { showMusicPanel = false; showLooks.toggle() }
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button(action: onRetake) {
                Label(retakeTitle, systemImage: "arrow.counterclockwise")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .glass(26)
            }
            .buttonStyle(PressableStyle())
            GradientButton(title: purpose == .story ? "Publier" : "Envoyer", loading: exporting, enabled: !tooLong && !exporting) {
                player?.pause()
                musicPlayer.pause()
                if purpose == .story { confirmPublish = true } else { Task { await finish(visibility: nil) } }
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 20)
    }

    // MARK: Logic

    private func add(_ kind: StoryElement.Kind) {
        var el = StoryElement(kind: kind)
        // Stagger new elements so they don't stack exactly.
        let offset = CGFloat(elements.count % 4) * 0.06
        el.center = CGPoint(x: 0.5, y: 0.36 + offset)
        withAnimation(.spring(response: 0.3)) { elements.append(el) }
        Haptics.tap()
    }

    private func commitText() {
        guard let e = editing else { return }
        let text = e.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = elements.firstIndex(where: { $0.id == e.id }) {
            if text.isEmpty { elements.remove(at: i) } else { elements[i].kind = .text(text, e.style, e.color) }
        } else if !text.isEmpty {
            add(.text(text, e.style, e.color))
        }
        editing = nil
    }

    private func setup() async {
        look = initialLook
        switch draft {
        case .photo(let image):
            let base = await Task.detached(priority: .userInitiated) { NovaImaging.normalized(image, maxSide: 1280) }.value
            basePhoto = base
            mediaSize = base.size
        case .video(let url):
            let asset = AVURLAsset(url: url)
            duration = await DMMediaPrep.duration(of: url)
            if let track = try? await asset.loadTracks(withMediaType: .video).first,
               let natural = try? await track.load(.naturalSize),
               let t = try? await track.load(.preferredTransform) {
                let r = CGRect(origin: .zero, size: natural).applying(t)
                mediaSize = CGSize(width: abs(r.width), height: abs(r.height))
            }
            // Cancelled while loading (fast Annuler/retake): never start an orphan player.
            guard !Task.isCancelled else { return }
            MediaAudio.preparePlayback()
            if isStory, let d = duration {
                trimEnd = min(d, maxDuration)
                if d > maxDuration + 0.5 { showMusicPanel = true }
            }
            let item = AVPlayerItem(asset: asset)
            if isStory, trimEnd > 0 { item.forwardPlaybackEndTime = CMTime(seconds: trimEnd, preferredTimescale: 600) }
            let p = AVPlayer(playerItem: item)
            let box = loopBox
            looper = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak p] _ in
                guard let p else { return }
                MainActor.assumeIsolated {
                    guard MediaAudio.activePlayer === p else { return }
                    p.seek(to: CMTime(seconds: box.start, preferredTimescale: 600)); p.play()
                }
            }
            player = p
            MediaAudio.register(p)
            await refreshLook()
            guard !Task.isCancelled, player === p else { return }
            p.play()
        case .audio: break
        }
    }

    private func refreshLook() async {
        switch draft {
        case .photo:
            guard let base = basePhoto else { return }
            if look.isIdentity { previewPhoto = nil; return }
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let current = look
            let img = await Task.detached(priority: .userInitiated) {
                NovaImaging.renderPhoto(base, look: current, overlay: nil, maxSide: 1280)
            }.value
            guard !Task.isCancelled else { return }
            previewPhoto = img
        case .video:
            guard let item = player?.currentItem else { return }
            if look.isIdentity { item.videoComposition = nil; return }
            if let comp = try? await NovaImaging.videoComposition(for: item.asset, look: look, overlay: nil), !Task.isCancelled {
                item.videoComposition = comp
            }
        case .audio: break
        }
    }

    // MARK: Music

    private var panelHeight: CGFloat {
        var rows = 0
        if music != nil { rows += 2 + (musicLength > clipLength + 0.5 ? 1 : 0) }
        if draft.isVideo { rows += (music != nil ? 1 : 0) + ((duration ?? 0) > 1.5 ? 2 : 0) } else { rows += 1 }
        return CGFloat(rows) * 40 + 36
    }

    private func pickMusic(_ choice: StoryMusicChoice, length: Double) {
        music = choice
        musicLength = max(1, length)
        musicStart = 0
        musicVolume = choice.volume
        if draft.isVideo { originalVolume = 0.5; player?.volume = 0.5 }
        if let i = elements.firstIndex(where: { if case .music = $0.kind { true } else { false } }) {
            elements[i].kind = .music(choice.title)
        } else {
            var el = StoryElement(kind: .music(choice.title))
            el.center = CGPoint(x: 0.5, y: 0.2)
            withAnimation(.spring(response: 0.3)) { elements.append(el) }
        }
        withAnimation(.spring(response: 0.3)) { showLooks = false; showMusicPanel = true }
        Haptics.success()
    }

    private func removeMusic() {
        musicPlayer.stop()
        music = nil
        originalVolume = 1
        player?.volume = 1
        withAnimation(.easeOut(duration: 0.2)) {
            elements.removeAll { if case .music = $0.kind { true } else { false } }
            if !draft.isVideo { showMusicPanel = false }
        }
    }

    private func refreshMusicPreview() async {
        guard let music else { musicPlayer.stop(); return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        do {
            let url: URL
            if let path = music.path {
                url = try await MediaURLStore.shared.url(for: MediaRef(bucket: Supa.privateBucket, path: path, publicURL: nil))
            } else if let s = music.url, let u = URL(string: s) {
                url = u
            } else { return }
            guard !Task.isCancelled else { return }
            await musicPlayer.play(url: url, key: "editor", start: musicStart, length: clipLength, volume: musicVolume)
            if draft.isVideo, let player {
                await player.seek(to: CMTime(seconds: trimStart, preferredTimescale: 600))
                guard !Task.isCancelled else { return }
                MediaAudio.register(player)
                player.play()
            }
        } catch {
            errorText = "Musique indisponible : \(friendlyMessage(error))"
        }
    }

    /// Pause + detach the item + drop the loop observer, then release the audio session.
    private func teardownPlayer() {
        if let looper { NotificationCenter.default.removeObserver(looper) }
        looper = nil
        MediaAudio.stopPlayer(player)
        player = nil
    }

    private func finish(visibility: String?) async {
        guard !exporting else { return }
        teardownPlayer()
        musicPlayer.stop()
        if isStory {
            var m = music
            m?.start = musicStart
            m?.volume = musicVolume
            let fullVideo = (duration ?? 0)
            let trimmed = draft.isVideo && (trimStart > 0.05 || (trimEnd > 0 && trimEnd < fullVideo - 0.05))
            StoryPublisher.shared.pendingExtras = StoryExtras(
                music: m, originalVolume: originalVolume,
                photoSeconds: photoSeconds,
                trim: trimmed ? trimStart...trimEnd : nil)
        }
        errorText = nil
        exporting = true
        defer { exporting = false }
        let current = look
        do {
            switch draft {
            case .photo(let image):
                if current.isIdentity && elements.isEmpty {
                    onFinish(draft, visibility); return
                }
                let pixel = image.size.width * image.scale
                let pixelH = image.size.height * image.scale
                let s = min(1, 2048 / max(pixel, pixelH))
                let overlay = StoryOverlayRenderer.render(elements, canvas: canvasSize,
                                                          pixelSize: CGSize(width: pixel * s, height: pixelH * s))
                let out = await Task.detached(priority: .userInitiated) {
                    NovaImaging.renderPhoto(image, look: current, overlay: overlay, maxSide: 2048)
                }.value
                Haptics.success()
                onFinish(.photo(out), visibility)
            case .video(let url):
                if current.isIdentity && elements.isEmpty {
                    onFinish(draft, visibility); return
                }
                let s = min(1, 1280 / max(mediaSize.width, mediaSize.height))
                let overlay = StoryOverlayRenderer.render(elements, canvas: canvasSize,
                                                          pixelSize: CGSize(width: mediaSize.width * s, height: mediaSize.height * s))
                let out = try await NovaImaging.renderVideo(url, look: current, overlay: overlay)
                Haptics.success()
                onFinish(.video(out), visibility)
            case .audio: break
            }
        } catch {
            if isStory { StoryPublisher.shared.pendingExtras = nil }
            errorText = "La préparation a échoué : \(friendlyMessage(error))"
            Haptics.error()
        }
    }
}

/// Bare AVPlayerLayer (no playback controls) so text and stickers can sit on top of the video.
struct VideoPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .black
        // Whole frame visible: the editor canvas already matches the clip's ratio,
        // and the story viewer shows neutral bands instead of cropping.
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.player = player
        return v
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {
        if uiView.playerLayer.player !== player { uiView.playerLayer.player = player }
    }
}
