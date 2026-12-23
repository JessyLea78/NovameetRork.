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
    @State private var showStoryComments = false
    /// Keep each unsent response attached to its Story while the viewer advances.
    @State private var replyDrafts: [UUID: String] = [:]
    @FocusState private var replyFocused: Bool
    @State private var replyRecorder = VoiceRecorder()
    @State private var replyVoiceStarting = false
    @State private var replyVoiceDraft: URL?
    @State private var showVoicePermissionAlert = false
    @State private var remoteDraftTasks: [UUID: Task<Void, Never>] = [:]
    @State private var remoteVoiceSaving = false
    @State private var sendingReply = false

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
    private var blocksStoryGestures: Bool {
        replyFocused || !replyText.isEmpty || replyVoiceStarting || replyRecorder.phase == .recording || replyVoiceDraft != nil || sendingReply
    }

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
            // While composing, only the explicit controls may advance this Story.
            .allowsHitTesting(!blocksStoryGestures)

            VStack(spacing: 10) {
                bars
                topRow
                Spacer()
                if !isMine {
                    replyBar
                    reactions
                }
            }
            .padding(.horizontal, 12)

            if paused && !blocksStoryGestures {
                Button { paused = false } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reprendre la story")
            }

            if let sentEmoji {
                Text(sentEmoji).font(.system(size: 110))
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .overlay { ToastOverlay() }
        .offset(y: dragY)
        .gesture(DragGesture().onChanged { v in
            guard !blocksStoryGestures else { return }
            if v.translation.height > 0 { dragY = v.translation.height }
        }.onEnded { v in
            guard !blocksStoryGestures else { dragY = 0; return }
            if v.translation.height > 120 { dismiss() } else { withAnimation { dragY = 0 } }
        })
        .statusBarHidden()
        .onAppear {
            groupIndex = startIndex
            if let accountId = session.userId {
                replyDrafts = StoryReplyDraftStore.load(accountId: accountId)
                loadVoiceDraft()
            }
        }
        .onChange(of: story?.id) { _, _ in loadVoiceDraft() }
        .onChange(of: replyRecorder.phase) { _, phase in
            if phase == .recorded, let storyId = story?.id,
               let accountId = session.userId, let file = replyRecorder.file {
                StoryReplyDraftStore.saveAudio(file, accountId: accountId, storyId: storyId)
                let durableFile = StoryReplyDraftStore.audioURL(accountId: accountId, storyId: storyId)
                replyVoiceDraft = durableFile
                let duration = replyRecorder.elapsed
                replyRecorder.discard()
                remoteVoiceSaving = true
                Task {
                    do {
                        guard let durableFile else { throw NovaError("Brouillon vocal local introuvable.") }
                        _ = try await API.saveStoryReplyAudioDraft(story: storyId, file: durableFile, duration: duration)
                    }
                    catch { toast.show("Brouillon vocal enregistré sur cet appareil; synchronisation indisponible.", error: true) }
                    remoteVoiceSaving = false
                }
            } else if phase == .denied {
                replyVoiceStarting = false
                showVoicePermissionAlert = true
            }
        }
        .task(id: "\(groupIndex)-\(storyIndex)") { await run() }
        .onChange(of: replyFocused) { _, focused in
            if focused { paused = true }
        }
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
        .onDisappear { MediaAudio.stopPlayer(videoPlayer); videoPlayer = nil; musicPlayer.stop(); replyRecorder.discard() }
        .confirmationDialog("Supprimer cette story ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deleteStory() }
        }
        .permissionAlert([.microphone], isPresented: $showVoicePermissionAlert)
        .sheet(isPresented: $showStoryComments, onDismiss: { paused = false }) {
            if let story { StoryCommentsSheet(storyId: story.id) }
        }
    }

    /// Réponse texte à une story, alignée sur la règle de `StoryReplyDraft`
    /// (1 à 500 caractères) qui reflète la contrainte de la table `story_replies`.
    private var replyBar: some View {
        HStack(spacing: 8) {
            TextField("Répondre à cette story…", text: replyTextBinding)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.16), in: Capsule())
                .focused($replyFocused)
                .submitLabel(.send)
                .onSubmit { if replyVoiceDraft == nil { sendReply() } }
                .disabled(sendingReply || replyVoiceDraft != nil || replyRecorder.phase == .recording || replyVoiceStarting)
            if replyRecorder.phase == .recording {
                Text(String.clock(replyRecorder.elapsed))
                    .font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(Nova.danger)
            } else if replyVoiceDraft != nil {
                Button {
                    if let storyId = story?.id, let accountId = session.userId {
                        StoryReplyDraftStore.removeAudio(accountId: accountId, storyId: storyId)
                    }
                    replyVoiceDraft = nil
                } label: {
                    Image(systemName: "trash").foregroundStyle(Nova.danger).frame(width: 34, height: 38)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Supprimer le brouillon vocal")
            }
            Button {
                beginOrStopVoiceReply()
            } label: {
                if replyVoiceStarting { ProgressView().tint(.white).frame(width: 36, height: 36) }
                else {
                    Image(systemName: replyRecorder.phase == .recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(replyRecorder.phase == .recording ? Nova.danger : Nova.cyan)
                        .frame(width: 38, height: 38)
                }
            }
            .buttonStyle(.plain)
            .disabled(sendingReply || remoteVoiceSaving || replyVoiceStarting || (replyVoiceDraft != nil) || (!replyText.isEmpty && replyRecorder.phase != .recording))
            .accessibilityLabel(replyRecorder.phase == .recording ? "Arrêter l’enregistrement vocal" : "Enregistrer une réponse vocale")
            if blocksStoryGestures {
                Button(action: advanceFromReply) {
                    Image(systemName: "arrow.right.to.line")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Color.white.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(sendingReply || replyVoiceStarting || replyRecorder.phase == .recording)
                .accessibilityLabel("Passer à la story suivante sans perdre le brouillon")
            }
            Button {
                if replyVoiceDraft != nil { sendVoiceReply() } else { sendReply() }
            } label: {
                if sendingReply {
                    ProgressView().tint(.white).frame(width: 34, height: 34)
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle((replyVoiceDraft != nil || replyDraft.canSend) ? Nova.cyan : Color.white.opacity(0.35))
                }
            }
            .buttonStyle(.plain)
            .disabled((replyVoiceDraft == nil && !replyDraft.canSend) || sendingReply || remoteVoiceSaving || replyVoiceStarting || replyRecorder.phase == .recording)
            .accessibilityLabel("Envoyer la réponse")
        }
        .padding(.bottom, 2)
    }

    private var replyText: String {
        guard let id = story?.id else { return "" }
        return replyDrafts[id] ?? ""
    }

    private var replyTextBinding: Binding<String> {
        Binding(
            get: { guard let id = story?.id else { return "" }; return replyDrafts[id] ?? "" },
            set: { value in
                guard let id = story?.id else { return }
                replyDrafts[id] = value
                if let accountId = session.userId {
                    StoryReplyDraftStore.save(replyDrafts, accountId: accountId)
                    syncRemoteDraft(storyId: id, body: value)
                }
            }
        )
    }

    private var replyDraft: StoryReplyDraft { StoryReplyDraft(replyText) }

    private func loadVoiceDraft() {
        guard let storyId = story?.id, let accountId = session.userId else {
            replyVoiceDraft = nil
            return
        }
        replyVoiceDraft = StoryReplyDraftStore.audioURL(accountId: accountId, storyId: storyId)
        Task {
            do {
                guard let remote = try await API.fetchStoryReplyDraft(story: storyId), self.story?.id == storyId else { return }
                if self.replyDrafts[storyId]?.isEmpty != false, !remote.body.isEmpty {
                    self.replyDrafts[storyId] = remote.body
                    StoryReplyDraftStore.save(self.replyDrafts, accountId: accountId)
                }
                if self.replyVoiceDraft == nil, self.replyDrafts[storyId]?.isEmpty != false,
                   let path = remote.audioPath {
                    let data = try await API.downloadStoryReplyDraftAudio(path: path)
                    guard self.story?.id == storyId, self.replyVoiceDraft == nil else { return }
                    StoryReplyDraftStore.saveAudio(data, accountId: accountId, storyId: storyId)
                    self.replyVoiceDraft = StoryReplyDraftStore.audioURL(accountId: accountId, storyId: storyId)
                }
            } catch {
                if !ServerFeature.isMissingServerObject(String(describing: error)) {
                    print("[NovaMeet] Story reply draft sync read failed: \(error)")
                }
            }
        }
    }

    private func syncRemoteDraft(storyId: UUID, body: String) {
        remoteDraftTasks[storyId]?.cancel()
        remoteDraftTasks[storyId] = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            do {
                if body.isEmpty { try await API.deleteStoryReplyDraft(story: storyId) }
                else { try await API.saveStoryReplyDraft(story: storyId, body: body) }
            } catch {
                if !Task.isCancelled && !ServerFeature.isMissingServerObject(String(describing: error)) {
                    print("[NovaMeet] Story reply draft sync write failed: \(error)")
                }
            }
            remoteDraftTasks[storyId] = nil
        }
    }

    private func beginOrStopVoiceReply() {
        if replyRecorder.phase == .recording {
            replyRecorder.stop()
            return
        }
        guard replyVoiceDraft == nil, replyText.isEmpty else { return }
        guard !CallManager.shared.isPresented else {
            toast.show("Une réponse vocale n’est pas disponible pendant un appel.", error: true)
            return
        }
        replyFocused = false
        paused = true
        replyVoiceStarting = true
        Task {
            await replyRecorder.start()
            replyVoiceStarting = false
            if replyRecorder.phase == .denied { showVoicePermissionAlert = true }
        }
    }

    private func sendVoiceReply() {
        guard let story, let author = group?.userId, !isMine,
              let file = replyVoiceDraft else { return }
        remoteDraftTasks[story.id]?.cancel()
        remoteDraftTasks[story.id] = nil
        sendingReply = true
        Task {
            do {
                let remoteDraft = try? await API.fetchStoryReplyDraft(story: story.id)
                let duration = try AVAudioPlayer(contentsOf: file).duration
                try await API.replyWithAudioToStory(story.id, author: author, file: file, duration: duration)
                try? await API.deleteStoryReplyDraft(story: story.id)
                if let path = remoteDraft?.audioPath { await API.removeStoryReplyDraftAudio(path: path) }
                if let accountId = session.userId {
                    StoryReplyDraftStore.removeAudio(accountId: accountId, storyId: story.id)
                }
                replyVoiceDraft = nil
                Haptics.success()
                toast.show("Réponse vocale envoyée dans votre conversation privée.")
            } catch {
                toast.error(error)
            }
            sendingReply = false
        }
    }

    private func advanceFromReply() {
        replyFocused = false
        paused = false
        next()
    }

    private func sendReply() {
        guard let story, let author = group?.userId, !isMine else { return }
        let draft = replyDraft
        if let message = draft.validationMessage {
            toast.show(message, error: true)
            return
        }
        remoteDraftTasks[story.id]?.cancel()
        remoteDraftTasks[story.id] = nil
        sendingReply = true
        Task {
            do {
                let remoteDraft = try? await API.fetchStoryReplyDraft(story: story.id)
                let transport = try await API.replyToStory(story.id, author: author, draft: draft)
                do { try await API.deleteStoryReplyDraft(story: story.id) }
                catch { print("[NovaMeet] Story reply draft delete failed: \(error)") }
                if let path = remoteDraft?.audioPath { await API.removeStoryReplyDraftAudio(path: path) }
                replyDrafts[story.id] = nil
                if let accountId = session.userId {
                    StoryReplyDraftStore.save(replyDrafts, accountId: accountId)
                }
                Haptics.success()
                switch transport {
                case .storyReplies:
                    toast.show("Réponse envoyée.")
                case .directMessage:
                    // Enregistrée en message privé : l'auteur la voit immédiatement,
                    // la conversation est synchronisée en temps réel et il est notifié.
                    toast.show("Réponse enregistrée et envoyée à \(story.author?.name ?? "l'auteur") : elle apparaît dans votre conversation.")
                }
            } catch {
                toast.error(error)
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
            Button { paused = true; showStoryComments = true } label: {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40)
            }
            .accessibilityLabel("Commentaires de la story")
            if isMine {
                Button { paused = true; confirmDelete = true } label: {
                    Image(systemName: "trash").font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40)
                }
                .accessibilityLabel("Supprimer la story")
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 20, weight: .semibold)).frame(width: 40, height: 40)
            }
            .disabled(blocksStoryGestures)
            .accessibilityLabel(blocksStoryGestures ? "Fermer indisponible pendant la rédaction; passez à la story suivante pour conserver le brouillon" : "Fermer")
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
        if story?.kind == "video" {
            duration = min(max(story?.durationSeconds ?? 5, 1), 60)
        } else {
            // NULL keeps the historic five-second photo cadence; video timing remains separate.
            duration = StoryPhotoDurationPolicy.normalized(story?.photoDisplaySeconds)
        }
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
                                       length: StoryPhotoDurationPolicy.isManual(kind: story.kind, duration: duration) ? 15 : duration,
                                       volume: story.musicVolume ?? 0.8)
                if paused { musicPlayer.pause() }
            }
        }
        // photo_display_seconds = 0 is reserved for photo stories that advance only on user input.
        // The legacy duration_seconds field remains untouched and is never used for photo timing.
        if let story, StoryPhotoDurationPolicy.isManual(kind: story.kind, duration: duration) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
            }
            return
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
                _ = try await API.react(story: story.id, author: group?.userId, emoji: emoji)
                Haptics.success()
            } catch {
                toast.error(error)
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
