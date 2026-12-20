import SwiftUI
import AVFoundation

/// Full-screen story player: progress bars, auto-advance, tap zones, emoji reactions.
struct StoryViewer: View {
    let groups: [StoryGroup]
    let startIndex: Int
    var onChange: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast

    @State private var groupIndex = 0
    @State private var storyIndex = 0
    @State private var progress: Double = 0
    @State private var paused = false
    @State private var sentEmoji: String?
    @State private var dragY: CGFloat = 0
    @State private var confirmDelete = false
    @State private var replyText = ""
    @State private var sendingReply = false
    /// Passe à true si le serveur ne connaît pas encore `story_replies` (migration 46
    /// non appliquée) : la barre disparaît au lieu d'échouer à chaque envoi.
    @State private var replyUnavailable = false

    @State private var duration: Double = 5
    @State private var videoPlayer: AVPlayer?
    @SwiftUI.Environment(\SwiftUI.EnvironmentValues.scenePhase) private var scenePhase
    @State private var wasPlayingBeforeBackground = false
    @State private var videoLoading = false
    @State private var musicPlayer = StoryMusicPlayer()
    private let emojis = ["❤️", "🔥", "😂", "😮", "😢", "👏"]

    private var group: StoryGroup? { groups.indices.contains(groupIndex) ? groups[groupIndex] : nil }
    private var story: Story? {
        guard let group, group.stories.indices.contains(storyIndex) else { return nil }
        return group.stories[storyIndex]
    }
    private var isMine: Bool { group?.userId == session.userId }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let story {
                if story.kind == "video" {
                    ZStack {
                        if let videoPlayer {
                            VideoPlayerLayer(player: videoPlayer)
                        }
                        if videoLoading { ProgressView().tint(.white) }
                    }
                    .ignoresSafeArea()
                    .id(story.id)
                    .accessibilityLabel("Story vidéo")
                } else {
                    MediaImage(ref: story.media, fit: true)
                        .ignoresSafeArea()
                        .id(story.id)
                        .transition(.opacity)
                }
            }
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).onTapGesture { previous() }
                Color.clear.contentShape(Rectangle()).onTapGesture { next() }
            }
            .onLongPressGesture(minimumDuration: 0.2, maximumDistance: 30) {} onPressingChanged: { paused = $0 }

            VStack(spacing: 10) {
                bars
                topRow
                Spacer()
                if !isMine {
                    if !replyUnavailable { replyBar }
                    reactions
                }
            }
            .padding(.horizontal, 12)

            if let sentEmoji {
                Text(sentEmoji).font(.system(size: 110))
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .overlay { ToastOverlay() }
        .offset(y: dragY)
        .gesture(DragGesture().onChanged { v in if v.translation.height > 0 { dragY = v.translation.height } }
            .onEnded { v in if v.translation.height > 120 { dismiss() } else { withAnimation { dragY = 0 } } })
        .statusBarHidden()
        .onAppear { groupIndex = startIndex }
        .task(id: "\(groupIndex)-\(storyIndex)") { await run() }
        .onChange(of: paused) { _, p in
            if p { videoPlayer?.pause(); musicPlayer.pause() } else if let videoPlayer { MediaAudio.register(videoPlayer); videoPlayer.play(); musicPlayer.resume() } else { musicPlayer.resume() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                wasPlayingBeforeBackground = !paused && videoPlayer?.rate != 0 && videoPlayer != nil
                videoPlayer?.pause()
                musicPlayer.pause()
            } else if wasPlayingBeforeBackground, !paused {
                wasPlayingBeforeBackground = false
                if let videoPlayer { MediaAudio.register(videoPlayer); videoPlayer.play() }
                musicPlayer.resume()
            }
        }
        .onDisappear { MediaAudio.stopPlayer(videoPlayer); videoPlayer = nil; musicPlayer.stop() }
        .confirmationDialog("Supprimer cette story ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deleteStory() }
        }
    }

    /// Réponse texte à une story, alignée sur la règle de `StoryReplyDraft`
    /// (1 à 500 caractères) qui reflète la contrainte de la table `story_replies`.
    private var replyBar: some View {
        HStack(spacing: 8) {
            TextField("Répondre à cette story…", text: $replyText)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.16), in: Capsule())
                .submitLabel(.send)
                .onSubmit { sendReply() }
                .disabled(sendingReply)
            Button {
                sendReply()
            } label: {
                if sendingReply {
                    ProgressView().tint(.white).frame(width: 34, height: 34)
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(replyDraft.canSend ? Nova.cyan : Color.white.opacity(0.35))
                }
            }
            .buttonStyle(.plain)
            .disabled(!replyDraft.canSend || sendingReply)
            .accessibilityLabel("Envoyer la réponse")
        }
        .padding(.bottom, 2)
    }

    private var replyDraft: StoryReplyDraft { StoryReplyDraft(replyText) }

    private func sendReply() {
        guard let story, !isMine else { return }
        let draft = replyDraft
        if let message = draft.validationMessage {
            toast.show(message, error: true)
            return
        }
        sendingReply = true
        Task {
            do {
                try await API.replyToStory(story.id, draft: draft)
                replyText = ""
                Haptics.success()
                toast.show("Réponse envoyée.")
            } catch {
                let message = error.localizedDescription
                if ServerFeature.isMissingServerObject(message) {
                    replyUnavailable = true
                    replyText = ""
                    toast.show(ServerFeature.replyUnavailableMessage)
                } else {
                    toast.error(error)
                }
            }
            sendingReply = false
        }
    }

    private var bars: some View {
        HStack(spacing: 4) {
            ForEach(Array((group?.stories ?? []).enumerated()), id: \.element.id) { i, _ in
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.3))
                        Capsule().fill(.white)
                            .frame(width: geo.size.width * (i < storyIndex ? 1 : (i == storyIndex ? progress : 0)))
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.top, 8)
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            Avatar(url: group?.author?.avatarURL, name: group?.author?.name ?? "", size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(isMine ? "Ma story" : (group?.author?.name ?? "")).font(.subheadline.weight(.semibold))
                if let story {
                    HStack(spacing: 6) {
                        Text(relativeTime(story.createdAt))
                        if let title = story.musicTitle, story.music != nil {
                            Label(title, systemImage: "music.note").lineLimit(1)
                                .accessibilityLabel("Musique : \(title)")
                        }
                    }
                    .font(.caption).opacity(0.85)
                }
            }
            .foregroundStyle(.white)
            Spacer()
            if isMine {
                Button { paused = true; confirmDelete = true } label: {
                    Image(systemName: "trash").font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40)
                }
                .accessibilityLabel("Supprimer la story")
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 20, weight: .semibold)).frame(width: 40, height: 40)
            }
            .accessibilityLabel("Fermer")
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 4)
    }

    private var reactions: some View {
        HStack(spacing: 8) {
            ForEach(emojis, id: \.self) { e in
                Button { react(e) } label: {
                    Text(e).font(.system(size: 30)).frame(maxWidth: .infinity).frame(height: 54)
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, 8)
        .glass(27)
        .padding(.bottom, 10)
    }

    private func run() async {
        progress = 0
        MediaAudio.stopPlayer(videoPlayer)
        videoPlayer = nil
        musicPlayer.stop()
        duration = min(max(story?.durationSeconds ?? 5, 1), 60)
        if let story, story.kind == "video" {
            // Video stories last as long as the clip (60 s max), driven by the player clock.
            videoLoading = true
            do {
                let url = try await MediaURLStore.shared.url(for: story.media)
                let asset = AVURLAsset(url: url)
                let d = (try? await asset.load(.duration).seconds) ?? 15
                if Task.isCancelled { videoLoading = false; return }
                duration = min(max(d.isFinite ? d : 15, 1), 60)
                MediaAudio.preparePlayback()
                guard !Task.isCancelled else { videoLoading = false; return }
                let p = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                if story.music != nil { p.volume = Float(min(max(story.originalVolume ?? 1, 0), 1)) }
                videoPlayer = p
                MediaAudio.register(p)
                if !paused { p.play() }
            } catch {
                MediaURLStore.shared.forget(story.media)
                toast.show("Vidéo indisponible.", error: true)
            }
            videoLoading = false
        }
        if let story, let ref = story.music, !Task.isCancelled {
            if let url = try? await MediaURLStore.shared.url(for: ref), !Task.isCancelled {
                await musicPlayer.play(url: url, key: story.id.uuidString, start: story.musicStart ?? 0,
                                       length: duration, volume: story.musicVolume ?? 0.8)
                if paused { musicPlayer.pause() }
            }
        }
        let step = 0.05
        while progress < 1 {
            try? await Task.sleep(for: .seconds(step))
            if Task.isCancelled { return }
            guard !paused else { continue }
            if let p = videoPlayer {
                let t = p.currentTime().seconds
                if t.isFinite, t > 0 { progress = t >= duration - 0.2 ? 1 : t / duration } else if p.timeControlStatus != .playing { continue }
                if p.currentItem?.status == .failed { progress += step / 5 }
            } else {
                progress += step / duration
            }
        }
        MediaAudio.stopPlayer(videoPlayer)
        videoPlayer = nil
        musicPlayer.stop()
        next()
    }

    private func next() {
        guard let group else { dismiss(); return }
        if storyIndex + 1 < group.stories.count {
            storyIndex += 1
        } else if groupIndex + 1 < groups.count {
            withAnimation { groupIndex += 1; storyIndex = 0 }
        } else {
            dismiss()
        }
    }

    private func previous() {
        if storyIndex > 0 { storyIndex -= 1 }
        else if groupIndex > 0 { withAnimation { groupIndex -= 1; storyIndex = 0 } }
        else { progress = 0 }
    }

    private func react(_ emoji: String) {
        guard let story else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { sentEmoji = emoji }
        Task {
            do {
                try await API.react(story: story.id, emoji: emoji)
                Haptics.success()
            } catch {
                let msg = friendlyMessage(error)
                toast.show(msg.contains("déjà pris") ? "Vous avez déjà réagi à cette story." : msg, error: true)
            }
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation { sentEmoji = nil }
        }
    }

    private func deleteStory() {
        guard let story else { return }
        Task {
            do {
                try await API.deleteStory(story.id)
                toast.show("Story supprimée.")
                onChange()
                dismiss()
            } catch {
                toast.error(error)
                paused = false
            }
        }
    }
}
