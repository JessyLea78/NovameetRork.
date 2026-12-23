import SwiftUI
import Supabase

/// Distinct Story discussion: unlike a Story reply, comments are stored on the Story and
/// visible only under its audience/expiry/block rules. Audio uses private-media URLs.
struct StoryCommentsSheet: View {
    let storyId: UUID
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(\.dismiss) private var dismiss
    @State private var comments: [StoryComment] = []
    @State private var loading = true
    @State private var error: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var voiceSending = false
    @State private var recorder = VoiceRecorder()
    @State private var showPermissionAlert = false
    @State private var pendingDelete: StoryComment?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if loading && comments.isEmpty {
                    ProgressView().tint(Nova.cyan).frame(maxHeight: .infinity)
                } else if let error, comments.isEmpty {
                    VStack(spacing: 12) {
                        ErrorBanner(message: error)
                        Button("Réessayer") { Task { await load() } }.foregroundStyle(Nova.cyan)
                    }.padding().frame(maxHeight: .infinity)
                } else if comments.isEmpty {
                    EmptyState(icon: "bubble.left.and.bubble.right", title: "Aucun commentaire",
                               message: "Ajoutez le premier commentaire à cette story.")
                        .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(comments) { comment in row(comment) }
                        }
                        .padding(16)
                    }
                    .refreshable { await load() }
                }
                composer
            }
            .background(Nova.bg)
            .navigationTitle("Commentaires de la story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { dismiss() } } }
            .novaNavBar()
        }
        .permissionAlert([.microphone], isPresented: $showPermissionAlert)
        .onChange(of: recorder.phase) { _, phase in if phase == .denied { showPermissionAlert = true } }
        .onDisappear { recorder.discard() }
        .task { await load() }
        .task { await listen() }
        .confirmationDialog("Supprimer ce commentaire ?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deletePending() }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        } message: { Text("Le commentaire vocal associé sera aussi supprimé du stockage privé.") }
    }

    private func row(_ comment: StoryComment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(url: comment.author?.avatarURL, name: comment.author?.name ?? "?", size: 36)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Text(comment.author?.username ?? "utilisateur")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(relativeTime(comment.createdAt)).font(.caption).foregroundStyle(Nova.secondary)
                }
                if comment.body != "🎤 Commentaire vocal" {
                    CaptionText(text: comment.body)
                }
                if let audio = comment.audio {
                    VoiceCommentPlayer(ref: audio, duration: comment.mediaDuration ?? 0)
                        .frame(maxWidth: 240, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
            if comment.userId == session.userId {
                Button(role: .destructive) { pendingDelete = comment } label: {
                    Image(systemName: "trash").font(.caption).foregroundStyle(Nova.secondary)
                        .frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Supprimer mon commentaire")
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 7) {
            if recorder.phase == .recording {
                HStack(spacing: 8) {
                    Image(systemName: "mic.fill").foregroundStyle(Nova.danger)
                    Text(String.clock(recorder.elapsed)).font(.caption.monospacedDigit()).foregroundStyle(.white)
                    Text("Enregistrement du commentaire vocal").font(.caption).foregroundStyle(Nova.secondary)
                    Spacer()
                }.padding(.horizontal, 16).padding(.top, 8)
            }
            HStack(spacing: 10) {
                TextField("", text: $draft,
                          prompt: Text("Commenter cette story…").foregroundStyle(.white.opacity(0.45)), axis: .vertical)
                    .lineLimit(1...4).focused($focused).foregroundStyle(.white)
                    .padding(.horizontal, 15).padding(.vertical, 11)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22))
                    .disabled(recorder.phase == .recording || recorder.phase == .recorded || sending || voiceSending)
                if recorder.phase == .recorded {
                    Button { recorder.discard() } label: { Image(systemName: "trash").foregroundStyle(Nova.danger) }
                        .accessibilityLabel("Supprimer l’enregistrement")
                    Button { recorder.togglePreview() } label: {
                        Image(systemName: recorder.previewing ? "pause.fill" : "play.fill").foregroundStyle(Nova.cyan)
                    }.accessibilityLabel(recorder.previewing ? "Mettre en pause" : "Écouter")
                    Button(action: sendVoice) {
                        Image(systemName: voiceSending ? "hourglass" : "arrow.up.circle.fill")
                            .font(.system(size: 28)).foregroundStyle(Nova.cyan)
                    }.disabled(voiceSending).accessibilityLabel("Envoyer le commentaire vocal")
                } else {
                    Button(action: toggleRecording) {
                        Image(systemName: recorder.phase == .recording ? "stop.circle.fill" : "mic.circle.fill")
                            .font(.system(size: 28)).foregroundStyle(recorder.phase == .recording ? Nova.danger : Nova.cyan)
                    }.disabled(sending || voiceSending || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel(recorder.phase == .recording ? "Arrêter l’enregistrement" : "Enregistrer un commentaire vocal")
                    Button(action: sendText) {
                        Image(systemName: sending ? "hourglass" : "arrow.up.circle.fill")
                            .font(.system(size: 28)).foregroundStyle(Nova.cyan)
                    }.disabled(sending || voiceSending || recorder.phase == .recording || recorder.phase == .recorded
                                || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Envoyer le commentaire")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
        .background(.ultraThinMaterial)
    }

    private func toggleRecording() {
        if recorder.phase == .recording { recorder.stop(); return }
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard !CallManager.shared.isPresented else {
            toast.show("Le micro est déjà utilisé par l’appel en cours.", error: true)
            return
        }
        focused = false
        Task { await recorder.start() }
    }

    private func sendText() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                try await API.addStoryComment(storyId, body: text)
                draft = ""
                await load()
                Haptics.success()
            } catch { toast.error(error) }
        }
    }

    private func sendVoice() {
        guard recorder.phase == .recorded, let file = recorder.file, !voiceSending else { return }
        voiceSending = true
        Task {
            defer { voiceSending = false }
            do {
                try await API.addVoiceStoryComment(storyId, file: file, duration: recorder.elapsed)
                recorder.discard()
                await load()
                Haptics.success()
            } catch { toast.error(error) }
        }
    }

    private func deletePending() {
        guard let comment = pendingDelete else { return }
        pendingDelete = nil
        Task {
            do {
                try await API.deleteStoryComment(comment.id)
                withAnimation { comments.removeAll { $0.id == comment.id } }
            } catch { toast.error(error) }
        }
    }

    private func load() async {
        do {
            comments = try await API.storyComments(storyId)
            error = nil
        } catch let loadError { error = friendlyMessage(loadError) }
        loading = false
    }

    private func listen() async {
        let channel = Supa.base.channel("story-comments-\(storyId.uuidString.lowercased())-\(UUID().uuidString.prefix(6))")
        let changes = channel.postgresChange(AnyAction.self, schema: "public", table: "story_comments",
                                             filter: "story_id=eq.\(storyId.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch {
            print("[NovaMeet] Story comments realtime failed: \(error)")
            return
        }
        for await _ in changes {
            try? await Task.sleep(for: .milliseconds(200))
            await load()
        }
        await channel.unsubscribe()
    }
}
