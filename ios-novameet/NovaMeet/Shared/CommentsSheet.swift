import SwiftUI
import Supabase
import AVFoundation

/// Real comments between accounts: one level of replies, likes, edit / delete own, report others,
/// live updates. Visibility and blocks are enforced by the database (RLS), never only by the UI.
struct CommentsSheet: View {
    let post: Post
    var onCountChange: (Int) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @State private var comments: [Comment] = []
    @State private var liked: Set<UUID> = []
    @State private var likeDelta: [UUID: Int] = [:]
    @State private var loading = true
    @State private var error: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var voiceRecorder = VoiceRecorder()
    @State private var voiceSending = false
    @State private var showVoicePermissionAlert = false
    @State private var replyTo: Comment?
    @State private var editing: Comment?
    @State private var reporting: Comment?
    @State private var deleting: Comment?
    @FocusState private var focused: Bool

    private var roots: [Comment] { comments.filter { $0.parentId == nil } }
    private func replies(_ c: Comment) -> [Comment] { comments.filter { $0.parentId == c.id } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if loading {
                        ProgressView().tint(Nova.secondary).frame(maxHeight: .infinity)
                    } else if let error {
                        VStack(spacing: 12) {
                            ErrorBanner(message: error)
                            Button("Réessayer") { Task { await load() } }.foregroundStyle(Nova.cyan)
                        }
                        .padding().frame(maxHeight: .infinity)
                    } else if comments.isEmpty {
                        EmptyState(icon: "bubble.left.and.bubble.right", title: "Aucun commentaire", message: "Soyez le premier à réagir.")
                            .frame(maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 14) {
                                ForEach(roots) { c in
                                    row(c, isReply: false)
                                    ForEach(replies(c)) { r in
                                        row(r, isReply: true).padding(.leading, 46)
                                    }
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 14)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .refreshable { await load() }
                    }
                }
                composer
            }
            .background(Nova.bg)
            .navigationTitle("Commentaires")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Nova.bg)
        .permissionAlert([.microphone], isPresented: $showVoicePermissionAlert)
        .onChange(of: voiceRecorder.phase) { _, phase in
            if phase == .denied { showVoicePermissionAlert = true }
        }
        .onDisappear { voiceRecorder.discard() }
        .task { await load() }
        .task { await listen() }
        .confirmationDialog("Signaler ce commentaire", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
            ForEach(ReportReason.all, id: \.self) { r in Button(r) { if let c = reporting { report(c, r) } } }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Supprimer ce commentaire ?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { if let c = deleting { delete(c) } }
        } message: { Text("Ses réponses seront aussi supprimées.") }
    }

    // MARK: Rows

    private func row(_ c: Comment, isReply: Bool) -> some View {
        let mine = c.userId == session.userId
        let isLiked = liked.contains(c.id)
        let likes = max(0, (c.likeCount ?? 0) + (likeDelta[c.id] ?? 0))
        return HStack(alignment: .top, spacing: 10) {
            Avatar(url: c.author?.avatarURL, name: c.author?.name ?? "?", size: isReply ? 28 : 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(c.author?.username ?? "utilisateur").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    if let au = c.author { RoleBadgeView(userId: au.id, verified: au.isVerified, size: 13) }
                    if c.userId == post.userId {
                        Text("Auteur").font(.caption2.weight(.bold)).foregroundStyle(Nova.cyan)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Nova.cyan.opacity(0.14), in: Capsule())
                    }
                    Text(relativeTime(c.createdAt)).font(.caption).foregroundStyle(Nova.secondary)
                    if c.editedAt != nil { Text("· modifié").font(.caption).foregroundStyle(Nova.secondary) }
                }
                CaptionText(text: c.body)
                if let audio = c.audio {
                    VoiceCommentPlayer(ref: audio, duration: c.mediaDuration ?? 0)
                        .frame(maxWidth: 210, alignment: .leading)
                }
                HStack(spacing: 16) {
                    if !isReply {
                        Button("Répondre") { startReply(c) }
                    }
                    if !mine { TranslateLink(text: c.body) }
                    Menu {
                        if mine {
                            Button("Modifier", systemImage: "pencil") { startEdit(c) }
                        }
                        if mine || post.userId == session.userId {
                            Button("Supprimer", systemImage: "trash", role: .destructive) { deleting = c }
                        }
                        if !mine {
                            Button("Signaler", systemImage: "flag") { reporting = c }
                        }
                        Button("Copier", systemImage: "doc.on.doc") { UIPasteboard.general.string = c.body }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 30, height: 22).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Options du commentaire")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Nova.secondary)
            }
            Spacer(minLength: 4)
            Button { toggleLike(c) } label: {
                VStack(spacing: 2) {
                    Image(systemName: isLiked ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isLiked ? Nova.pink : Nova.secondary)
                        .symbolEffect(.bounce, value: isLiked)
                    if likes > 0 { Text(compactCount(likes)).font(.caption2).foregroundStyle(Nova.secondary) }
                }
                .frame(width: 36, height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isLiked ? "Je n'aime plus ce commentaire" : "J'aime ce commentaire")
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    // MARK: Composer

    private var composer: some View {
        VStack(spacing: 0) {
            if let target = replyTo ?? editing {
                HStack {
                    Text(editing != nil ? "Modification du commentaire" : "Réponse à @\(target.author?.username ?? "")")
                        .font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
                    Spacer()
                    Button { cancelContext() } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.secondary)
                    }
                    .accessibilityLabel("Annuler")
                }
                .padding(.horizontal, 18).padding(.top, 8)
            }
            HStack(spacing: 10) {
                TextField("", text: $draft, prompt: Text(replyTo != nil ? "Votre réponse…" : "Ajouter un commentaire…").foregroundStyle(.white.opacity(0.45)), axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .disabled(voiceSending || voiceRecorder.phase == .recording || voiceRecorder.phase == .recorded)
                if editing == nil {
                    if voiceRecorder.phase == .recorded {
                        Button { voiceRecorder.discard() } label: {
                            Image(systemName: "trash").foregroundStyle(Nova.danger).frame(width: 32, height: 40)
                        }
                        .accessibilityLabel("Supprimer l’enregistrement vocal")
                        Button { voiceRecorder.togglePreview() } label: {
                            Image(systemName: voiceRecorder.previewing ? "pause.fill" : "play.fill")
                                .foregroundStyle(Nova.cyan).frame(width: 32, height: 40)
                        }
                        .accessibilityLabel(voiceRecorder.previewing ? "Mettre en pause l’écoute" : "Écouter l’enregistrement")
                        Button(action: sendVoiceComment) {
                            Image(systemName: voiceSending ? "hourglass" : "arrow.up.circle.fill")
                                .font(.system(size: 28)).foregroundStyle(Nova.cyan)
                        }
                        .disabled(voiceSending)
                        .accessibilityLabel("Envoyer le commentaire vocal")
                    } else {
                        if voiceRecorder.phase == .recording {
                            Text(String.clock(voiceRecorder.elapsed)).font(.caption.monospacedDigit()).foregroundStyle(Nova.danger)
                        }
                        Button(action: toggleVoiceRecording) {
                            Image(systemName: voiceRecorder.phase == .recording ? "stop.circle.fill" : "mic.circle.fill")
                                .font(.system(size: 27)).foregroundStyle(voiceRecorder.phase == .recording ? Nova.danger : Nova.cyan)
                        }
                        .disabled(voiceSending || sending || !trimmed.isEmpty || editing != nil || replyTo != nil)
                        .accessibilityLabel(voiceRecorder.phase == .recording ? "Arrêter l’enregistrement" : "Enregistrer un commentaire vocal")
                    }
                }
                Button(action: send) {
                    if sending { ProgressView().tint(.white).frame(width: 44, height: 44) } else {
                        Image(systemName: editing != nil ? "checkmark" : "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 44, height: 44).background(Nova.gradient, in: Circle())
                    }
                }
                .disabled(trimmed.isEmpty || trimmed.count > 1000 || sending || voiceSending || voiceRecorder.phase == .recording || voiceRecorder.phase == .recorded)
                .accessibilityLabel(editing != nil ? "Enregistrer" : "Envoyer")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
    }

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func startReply(_ c: Comment) {
        editing = nil
        replyTo = c
        if draft.isEmpty, let u = c.author?.username, c.userId != session.userId { draft = "@\(u) " }
        focused = true
    }

    private func startEdit(_ c: Comment) {
        replyTo = nil
        editing = c
        draft = c.body
        focused = true
    }

    private func cancelContext() {
        if editing != nil { draft = "" }
        replyTo = nil
        editing = nil
    }

    // MARK: Data

    private func load() async {
        error = nil
        do {
            let fresh = try await API.comments(post.id)
            withAnimation(.easeOut(duration: 0.2)) { comments = fresh }
            likeDelta = [:]
            liked = (try? await API.likedCommentIds(fresh.map(\.id))) ?? liked
        } catch {
            if comments.isEmpty { self.error = friendlyMessage(error) }
        }
        loading = false
    }

    /// Live updates from other accounts (RLS filters what each person receives).
    private func listen() async {
        let channel = Supa.base.channel("comments-\(post.id.uuidString.lowercased())-\(UUID().uuidString.prefix(6))")
        let changes = channel.postgresChange(AnyAction.self, schema: "public", table: "comments",
                                             filter: "post_id=eq.\(post.id.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch {
            print("[NovaMeet] comments realtime failed: \(error)")
            return
        }
        for await _ in changes {
            try? await Task.sleep(for: .milliseconds(250))
            await load()
        }
        await channel.unsubscribe()
    }

    private func toggleVoiceRecording() {
        if voiceRecorder.phase == .recording {
            voiceRecorder.stop()
            return
        }
        guard trimmed.isEmpty, editing == nil, replyTo == nil else { return }
        guard !CallManager.shared.isPresented else {
            toast.show("Le micro est déjà utilisé par l’appel en cours.", error: true)
            return
        }
        focused = false
        Task { await voiceRecorder.start() }
    }

    private func sendVoiceComment() {
        guard voiceRecorder.phase == .recorded, let file = voiceRecorder.file, !voiceSending else { return }
        voiceSending = true
        Task {
            defer { voiceSending = false }
            do {
                let duration = voiceRecorder.elapsed
                try await API.addVoiceComment(post.id, file: file, duration: duration)
                voiceRecorder.discard()
                onCountChange(1)
                await load()
                Haptics.success()
            } catch { toast.error(error) }
        }
    }

    private func send() {
        let body = trimmed
        guard !body.isEmpty, !sending else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                if let e = editing {
                    try await API.editComment(e.id, body: body)
                    editing = nil
                } else {
                    let parent = replyTo.map { $0.parentId ?? $0.id }
                    try await API.addComment(post.id, body: body, parent: parent)
                    onCountChange(1)
                    replyTo = nil
                }
                draft = ""
                await load()
                Haptics.success()
            } catch { toast.error(error) }
        }
    }

    private func toggleLike(_ c: Comment) {
        let on = !liked.contains(c.id)
        if on { liked.insert(c.id) } else { liked.remove(c.id) }
        likeDelta[c.id, default: 0] += on ? 1 : -1
        Haptics.soft()
        Task {
            do { try await API.setCommentLike(c.id, on: on) } catch {
                if on { liked.remove(c.id) } else { liked.insert(c.id) }
                likeDelta[c.id, default: 0] += on ? -1 : 1
                toast.error(error)
            }
        }
    }

    private func delete(_ c: Comment) {
        deleting = nil
        Task {
            do {
                try await API.deleteComment(c.id)
                let removed = 1 + replies(c).count
                withAnimation { comments.removeAll { $0.id == c.id || $0.parentId == c.id } }
                onCountChange(-removed)
                Haptics.success()
            } catch { toast.error(error) }
        }
    }

    private func report(_ c: Comment, _ reason: String) {
        reporting = nil
        Task {
            do {
                try await API.reportComment(c, reason: reason)
                toast.show("Merci, votre signalement a été envoyé à la modération.")
            } catch { toast.error(error) }
        }
    }
}

struct VoiceCommentPlayer: View {
    let ref: MediaRef
    let duration: Double
    @State private var player: AVPlayer?
    @State private var playing = false
    @State private var failed = false

    var body: some View {
        Button {
            if let player {
                if playing { player.pause(); playing = false }
                else { player.play(); playing = true }
            } else {
                Task {
                    do {
                        let url = try await MediaURLStore.shared.url(for: ref)
                        let next = AVPlayer(url: url)
                        player = next
                        next.play()
                        playing = true
                    } catch { failed = true }
                }
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: failed ? "exclamationmark.triangle.fill" : (playing ? "pause.fill" : "play.fill"))
                    .font(.system(size: 13, weight: .bold)).frame(width: 28, height: 28)
                    .background(Nova.cyan.opacity(0.18), in: Circle())
                Text(failed ? "Audio indisponible" : "Message vocal")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(String.clock(duration)).font(.caption2.monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.white.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(failed)
        .onDisappear { player?.pause() }
    }
}
