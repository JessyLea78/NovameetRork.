import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import Supabase

nonisolated struct MemberReadRow: Decodable, Sendable {
    let userId: UUID
    let lastReadAt: Date
    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case lastReadAt = "last_read_at"
    }
}

struct ChatView: View {
    let conversationId: UUID
    let other: Profile?

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(BadgeCenter.self) private var badges
    @Environment(CallManager.self) private var callManager
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router

    @State private var messages: [Message] = []
    @State private var legacyStoryReplies: [StoryReply] = []
    @State private var inviting = false
    @State private var callLog: [CallRow] = []
    @State private var otherReadAt: Date?
    @State private var loading = true
    @State private var error: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showGallery = false
    @State private var cameraMode: CaptureMode?
    @State private var review: DMReview?
    @State private var loadingPick = false
    @State private var outbox: DMOutbox
    @State private var showReport = false
    @State private var confirmBlock = false
    @State private var translateText: String?
    @State private var nightNoticeDismissed = false
    @State private var typing: TypingChannel
    @FocusState private var focused: Bool
    // Pagination: latest page first, older pages prepended by cursor on created_at.
    @State private var hasMoreOlder = false
    @State private var loadingOlder = false
    @State private var prepending = false
    private let pageSize = 50
    // Group header (loads the conversation row when opened without a single `other`).
    @State private var groupTitle: String?
    @State private var groupMembers: [Profile] = []
    // Push-to-talk voice messages.
    @State private var recorder = VoiceRecorder()
    @State private var holdStarted = false
    @State private var showPermissionAlert = false
    @State private var messagePendingRetraction: Message?

    init(conversationId: UUID, other: Profile?) {
        self.conversationId = conversationId
        self.other = other
        _outbox = State(initialValue: DMOutbox(conversationId: conversationId))
        _typing = State(initialValue: TypingChannel(conversationId: conversationId))
    }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.5)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if !loading, hasMoreOlder {
                            Button { Task { await loadOlder() } } label: {
                                HStack(spacing: 8) {
                                    if loadingOlder { ProgressView().tint(.white) }
                                    Text(loadingOlder ? "Chargement…" : "Charger les messages précédents")
                                }
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Color.white.opacity(0.09), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 12)
                            .onAppear { Task { await loadOlder() } }
                        }
                        if loading { ProgressView().tint(Nova.secondary).padding(.top, 40) }
                        if let error { ErrorBanner(message: error).padding() }
                        if !loading && messages.isEmpty && legacyStoryReplies.isEmpty && callLog.isEmpty && error == nil {
                            VStack(spacing: 10) {
                                Avatar(url: other?.avatarURL, name: other?.name ?? "", size: 84, ring: true)
                                HStack(spacing: 6) {
                                    Text(other?.name ?? "").font(.title3.bold()).foregroundStyle(.white)
                                    if let other { RoleBadgeView(userId: other.id, verified: other.isVerified, size: 16) }
                                }
                                if let other { LocalTimeChip(profile: other) }
                                if let other, !other.spoken.isEmpty {
                                    Text("Parle " + other.spoken.map(Borders.languageName).joined(separator: ", "))
                                        .font(.footnote).foregroundStyle(Nova.secondary)
                                }
                                Text("Dites bonjour 👋").foregroundStyle(Nova.secondary)
                            }
                            .padding(.top, 60)
                        }
                        ForEach(timelineRows) { row in
                            if row.showsTimestamp {
                                Text(row.item.date.formatted(.dateTime.locale(Locale(identifier: "fr_FR")).weekday(.abbreviated).hour().minute()))
                                    .font(.caption2).foregroundStyle(Nova.secondary).padding(.top, 10)
                            }
                            switch row.item {
                            case .message(let m): bubble(m)
                            case .legacyStoryReply(let r): legacyStoryReplyBubble(r)
                            case .call(let c): callEntry(c)
                            }
                        }
                        if typing.otherTyping {
                            TypingBubble().transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                        ForEach(outbox.items) { item in
                            PendingMediaBubble(item: item, onRetry: { outbox.retry(item.id) }, onCancel: { outbox.cancel(item.id) })
                        }
                        if outbox.items.isEmpty, let last = messages.last, last.senderId == session.userId, let read = otherReadAt, read >= last.createdAt {
                            Text("Vu").font(.caption2.weight(.semibold)).foregroundStyle(Nova.secondary)
                                .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 18)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.vertical, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .onChange(of: chatScrollTrigger) { _, _ in
                    scrollChatToBottom(proxy)
                }
            }
        }
        .safeAreaInset(edge: .top) { nightNotice }
        .safeAreaInset(edge: .bottom) { composer }
        .translationCard(for: $translateText)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .toolbar {
            ToolbarItem(placement: .principal) {
                if other == nil, let groupTitle {
                    VStack(spacing: 1) {
                        Text(groupTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                        if !groupMembers.isEmpty {
                            Text(groupMembers.map(\.name).joined(separator: ", "))
                                .font(.caption2).foregroundStyle(Nova.secondary).lineLimit(1)
                        }
                    }
                } else if let other {
                    NavigationLink(value: Route.profile(other.id)) {
                        HStack(spacing: 8) {
                            Avatar(url: other.avatarURL, name: other.name, size: 32)
                                .overlay(alignment: .bottomTrailing) { OnlineDot(userId: other.id, size: 11) }
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(spacing: 4) {
                                    Text(other.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    if other.placeName != nil { Text(other.flag).font(.caption) }
                                }
                                if typing.otherTyping {
                                    Text("écrit…").font(.caption2.weight(.semibold)).foregroundStyle(Nova.cyan)
                                } else if PresenceCenter.shared.isOnline(other.id) {
                                    Text("En ligne").font(.caption2.weight(.semibold)).foregroundStyle(Nova.mint)
                                } else if other.clock() != nil {
                                    LocalTimeChip(profile: other, compact: true)
                                } else {
                                    Text("@\(other.username)").font(.caption2).foregroundStyle(Nova.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let other {
                    Button { call(other, video: false) } label: { Image(systemName: "phone") }
                        .accessibilityLabel("Appel vocal")
                        .disabled(callManager.isPresented)
                    Button { call(other, video: true) } label: { Image(systemName: "video") }
                        .accessibilityLabel("Appel vidéo")
                        .disabled(callManager.isPresented)
                    Menu {
                        Menu {
                            ForEach([GameKind.tictactoe, .connect4, .rps]) { kind in
                                Button(kind.title, systemImage: kind.symbol) { invite(other, kind) }
                            }
                        } label: { Label("Inviter à jouer", systemImage: "gamecontroller") }
                        .disabled(inviting)
                        Button("Signaler", systemImage: "flag") { showReport = true }
                        Button("Bloquer", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .confirmationDialog("Supprimer ce message ?", isPresented: Binding(
            get: { messagePendingRetraction != nil },
            set: { if !$0 { messagePendingRetraction = nil } }
        ), titleVisibility: .visible) {
            Button("Supprimer pour tout le monde", role: .destructive) { retractStoryVoiceReply() }
            Button("Annuler", role: .cancel) { messagePendingRetraction = nil }
        } message: {
            Text("Le contenu et les médias privés de ce message seront retirés de la conversation.")
        }
        .confirmationDialog("Signaler cette personne", isPresented: $showReport, titleVisibility: .visible) {
            ForEach(ReportReason.all, id: \.self) { r in Button(r) { report(r) } }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Bloquer \(other?.name ?? "")?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Bloquer", role: .destructive) { block() }
        } message: { Text("Cette personne ne pourra plus vous écrire.") }
        .photosPicker(isPresented: $showGallery, selection: $photoItem, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            loadPicked(item)
        }
        .fullScreenCover(item: $cameraMode, onDismiss: { ChatAudio.restoreAmbient(callActive: callManager.isPresented) }) { mode in
            CameraCaptureView(initialMode: mode) { draft in outbox.send(draft) }
        }
        .fullScreenCover(item: $review, onDismiss: { ChatAudio.restoreAmbient(callActive: callManager.isPresented) }) { r in
            MediaReviewView(draft: r.draft, retakeTitle: "Changer", onRetake: {
                discard(r.draft)
                review = nil
                Task { try? await Task.sleep(for: .milliseconds(450)); showGallery = true }
            }, onCancel: {
                discard(r.draft)
                review = nil
            }, onSend: {
                outbox.send(r.draft)
                review = nil
            })
        }
        .task {
            outbox.onSent = { await fetchNew() }
            await load()
        }
        .task { await listen() }
        .task { await listenLegacyStoryReplies() }
        .task { await typing.run() }
        .miniNovaTip(.calls)
        .onChange(of: draft) { _, text in if session.profile?.invisible != true { typing.draftChanged(text) } }
        .onAppear {
            SoundCenter.shared.openConversation = conversationId
            if let other { PresenceCenter.shared.watch([other.id], key: "chat") }
        }
        .onDisappear {
            if SoundCenter.shared.openConversation == conversationId { SoundCenter.shared.openConversation = nil }
            PresenceCenter.shared.unwatch(key: "chat")
            // Leaving the conversation silences everything: a pending/ongoing voice
            // recording is cancelled and deleted (never sent), and any playing video or
            // voice message is stopped even if its bubble's own onDisappear already ran.
            recorder.cancelPendingStart()
            recorder.discard()
            MediaAudio.stopAllPlayback()
            Task { await typing.stop() }
        }
        .onChange(of: callManager.isPresented) { _, shown in
            if !shown { Task { await refreshCalls() } }
        }
        .permissionAlert([.microphone], isPresented: $showPermissionAlert)
        .onChange(of: recorder.phase) { _, phase in
            if phase == .denied { showPermissionAlert = true }
        }
    }

    // MARK: - Calls

    private enum TimelineItem: Identifiable {
        case message(Message)
        case legacyStoryReply(StoryReply)
        case call(CallRow)
        var id: UUID { switch self { case .message(let m): m.id; case .legacyStoryReply(let r): r.id; case .call(let c): c.id } }
        var date: Date { switch self { case .message(let m): m.createdAt; case .legacyStoryReply(let r): r.createdAt; case .call(let c): c.createdAt } }
    }

    private struct TimelineRow: Identifiable {
        let item: TimelineItem
        let showsTimestamp: Bool
        var id: UUID { item.id }
    }

    /// A legacy reply may already have a canonical DM copy from a rollout/restore window.
    private var deduplicatedLegacyStoryReplies: [StoryReply] {
        StoryReplyDeduplication.legacyOnly(legacyStoryReplies, messages: messages)
    }

    /// Messages, legacy table-only Story replies, and call history in one chronological thread.
    private var timeline: [TimelineItem] {
        let all = messages.map(TimelineItem.message) + deduplicatedLegacyStoryReplies.map(TimelineItem.legacyStoryReply) + callLog.map(TimelineItem.call)
        return all.sorted { $0.date < $1.date }
    }

    private var chatScrollTrigger: Int {
        messages.count + callLog.count + outbox.items.count + (typing.otherTyping ? 1 : 0)
    }

    /// Precompute timestamp boundaries outside the SwiftUI result-builder expression.
    private var timelineRows: [TimelineRow] {
        let items = timeline
        var rows: [TimelineRow] = []
        rows.reserveCapacity(items.count)
        for index in items.indices {
            let showTimestamp: Bool
            if index == items.startIndex {
                showTimestamp = true
            } else {
                let previousDate = items[index - 1].date
                let currentDate = items[index].date
                showTimestamp = currentDate.timeIntervalSince(previousDate) > 900
            }
            rows.append(TimelineRow(item: items[index], showsTimestamp: showTimestamp))
        }
        return rows
    }

    private func scrollChatToBottom(_ proxy: ScrollViewProxy) {
        guard !prepending else { return } // prepending older pages must not jump to the bottom
        withAnimation(.default) {
            proxy.scrollTo("bottom", anchor: UnitPoint.bottom)
        }
    }

    private func invite(_ other: Profile, _ kind: GameKind) {
        guard let key = kind.onlineKey, !inviting else { return }
        inviting = true
        Task {
            defer { inviting = false }
            do {
                let match = try await API.createGameInvite(to: other.id, game: key)
                API.notifyGameInvite(match.id)
                Haptics.success()
                router.openGame(.onlineMatch(match.id))
            } catch {
                Haptics.error()
                toast.show(friendlyGameMessage(error), error: true)
            }
        }
    }

    private func call(_ other: Profile, video: Bool) {
        focused = false
        // A call never overlaps a push-to-talk recording (microphone/session conflict).
        if recorder.phase == .recording { recorder.discard() }
        Task {
            // Ask/explain permissions from the UI side first; CallManager's own
            // requests then become no-ops. A wall of explanation, never a fake call.
            guard await PermissionGate.ensure([.microphone]) else { showPermissionAlert = true; return }
            if video { _ = await PermissionGate.ensure([.camera]) }
            await callManager.startCall(to: other, video: video)
        }
    }

    private func callEntry(_ c: CallRow) -> some View {
        let mine = c.callerId == session.userId
        let missed = !mine && (c.status == "missed" || c.status == "canceled")
        let title: String = switch c.status {
        case "ringing": "Appel en cours…"
        case "accepted": "Appel en cours"
        case "declined": mine ? "Appel refusé" : "Appel refusé par vous"
        case "busy": mine ? "Occupé" : "Appel manqué (occupé)"
        case "missed": mine ? "Pas de réponse" : "Appel manqué"
        case "canceled": mine ? "Appel annulé" : "Appel manqué"
        case "failed": "Appel interrompu"
        default: c.isVideo ? "Appel vidéo" : "Appel vocal"
        }
        let detail: String? = c.duration.map { CallView.duration($0) }
        return HStack {
            Spacer(minLength: 0)
            Button {
                if let other, !callManager.isPresented { call(other, video: c.isVideo) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: c.isVideo ? "video.fill" : (mine ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(missed ? Nova.danger : Nova.cyan)
                        .frame(width: 30, height: 30)
                        .background((missed ? Nova.danger : Nova.cyan).opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text((c.isVideo ? "Vidéo · " : "") + title)
                            .font(.footnote.weight(.semibold)).foregroundStyle(missed ? Nova.danger : .white)
                        Text(detail ?? "Toucher pour rappeler").font(.caption2).foregroundStyle(Nova.secondary)
                    }
                }
                .padding(.leading, 8).padding(.trailing, 14).padding(.vertical, 7)
                .background(Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Rappeler")
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .transition(.opacity)
    }

    private func refreshCalls() async {
        guard let fresh = try? await API.calls(in: conversationId) else { return }
        withAnimation(.spring(response: 0.3)) { callLog = fresh }
    }

    static let photoBody = "📷 Photo"
    static let videoBody = "🎥 Vidéo"
    static let audioBody = "🎤 Message vocal"

    private func isMediaPlaceholder(_ m: Message) -> Bool {
        (m.media != nil && (m.body == Self.photoBody || m.body == Self.videoBody || m.body == Self.audioBody))
            || (m.sharedPostId != nil && m.body == SharedPostCard.placeholderBody)
    }

    /// Gentle heads-up when it is the middle of the night for the other person.
    @ViewBuilder
    private var nightNotice: some View {
        if let other, !nightNoticeDismissed {
            TimelineView(.everyMinute) { ctx in
                if let clock = other.clock(now: ctx.date), clock.isLikelyAsleep {
                    HStack(spacing: 10) {
                        Image(systemName: "moon.zzz.fill").foregroundStyle(Nova.violet)
                        Text("Il est \(clock.time) pour \(other.firstName ?? other.name)" + (other.placeName.map { " (\($0))" } ?? "") + ". Votre message l'attendra au réveil.")
                            .font(.footnote).foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button { withAnimation { nightNoticeDismissed = true } } label: {
                            Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(Nova.secondary)
                        }
                        .accessibilityLabel("Masquer")
                    }
                    .padding(12)
                    .background(Nova.violet.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Nova.violet.opacity(0.4), lineWidth: 1))
                    .padding(.horizontal, 12).padding(.top, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    private func legacyStoryReplyBubble(_ reply: StoryReply) -> some View {
        let mine = reply.userId == session.userId
        return HStack {
            if mine { Spacer(minLength: 60) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                Text(mine ? "Vous avez répondu à une story" : "\(other?.name ?? "Votre contact") a répondu à une story")
                    .font(.caption2.weight(.semibold)).foregroundStyle(Nova.secondary)
                StoryReplyPreview(storyId: reply.storyId, senderName: mine ? "Vous" : (other?.name ?? "Votre contact"))
                Text(reply.body)
                    .font(.system(size: 16)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(mine ? Nova.violet.opacity(0.85) : Color.white.opacity(0.09),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if !mine { Spacer(minLength: 60) }
        }
        .padding(.horizontal, 12)
        .transition(.opacity)
    }

    private func bubble(_ m: Message) -> some View {
        let mine = m.senderId == session.userId
        return HStack {
            if mine { Spacer(minLength: 60) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                if groupTitle != nil, !mine {
                    Text(groupMembers.first(where: { $0.id == m.senderId })?.name ?? "Membre")
                        .font(.caption2.weight(.semibold)).foregroundStyle(Nova.secondary).padding(.leading, 4)
                }
                if m.retractedAt != nil {
                    Text("Message supprimé")
                        .font(.subheadline.italic()).foregroundStyle(Nova.secondary)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else if let storyId = m.storyId {
                    StoryReplyPreview(storyId: storyId, senderName: mine ? "Vous" : (other?.name ?? "Votre contact"))
                }
                if m.retractedAt == nil, m.isAudio, m.media != nil {
                    VoiceMessageBubble(message: m, mine: mine)
                } else if m.retractedAt == nil, let ref = m.media {
                    Group {
                        if m.isVideo { DMVideoBubble(message: m) } else { MediaImage(ref: ref, fit: true) }
                    }
                    .frame(width: 220, height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                if m.retractedAt == nil, let pid = m.sharedPostId {
                    SharedPostCard(postId: pid)
                }
                if !m.body.isEmpty && !isMediaPlaceholder(m) {
                    VStack(alignment: .leading, spacing: 4) {
                    Text(m.body)
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background {
                            if mine {
                                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LinearGradient(colors: [Nova.blue, Nova.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                            } else {
                                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.09))
                            }
                        }
                    if !mine { TranslateLink(text: m.body).padding(.leading, 6) }
                    }
                }
            }
            .contextMenu {
                if m.retractedAt != nil {
                    Label("Message supprimé", systemImage: "trash")
                } else {
                    if !m.body.isEmpty && !isMediaPlaceholder(m) {
                        Button("Copier", systemImage: "doc.on.doc") { UIPasteboard.general.string = m.body }
                        Button("Traduire", systemImage: "translate") { translateText = m.body }
                    }
                    if mine {
                        Button("Supprimer pour tout le monde", systemImage: "trash", role: .destructive) {
                            messagePendingRetraction = m
                        }
                    }
                }
            }
            if !mine { Spacer(minLength: 60) }
        }
        .padding(.horizontal, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var composer: some View {
        VStack(spacing: 6) {
        if recorder.phase == .recording {
            HStack(spacing: 10) {
                Image(systemName: "mic.fill").foregroundStyle(Nova.danger)
                Text(String.clock(recorder.elapsed)).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(.white)
                Capsule().fill(Nova.danger.opacity(0.3)).frame(width: 90, height: 6)
                    .overlay(alignment: .leading) { Capsule().fill(Nova.danger).frame(width: max(6, 90 * recorder.level), height: 6) }
                Text("Relâchez pour envoyer").font(.caption).foregroundStyle(Nova.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        HStack(spacing: 10) {
            Menu {
                Button("Prendre une photo", systemImage: "camera") { openCamera(.photo) }
                Button("Filmer une vidéo", systemImage: "video") { openCamera(.video) }
            } label: {
                Image(systemName: "camera.fill").font(.system(size: 18)).foregroundStyle(Nova.cyan)
                    .frame(width: 42, height: 42).glass(21)
            }
            .disabled(callManager.isPresented)
            .accessibilityLabel("Appareil photo")
            .accessibilityHint("Prendre une photo ou filmer une vidéo")
            Button { focused = false; showGallery = true } label: {
                Group {
                    if loadingPick { ProgressView().tint(Nova.cyan) } else {
                        Image(systemName: "photo.on.rectangle").font(.system(size: 18)).foregroundStyle(Nova.cyan)
                    }
                }
                .frame(width: 42, height: 42).glass(21)
            }
            .disabled(loadingPick)
            .accessibilityLabel("Galerie : photo ou vidéo")
            TextField("", text: $draft, prompt: Text("Message…").foregroundStyle(.white.opacity(0.45)), axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {} label: {
                    Image(systemName: recorder.phase == .recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 17)).foregroundStyle(recorder.phase == .recording ? Nova.danger : Nova.cyan)
                        .frame(width: 42, height: 42).glass(21)
                }
                .disabled(callManager.isPresented)
                .accessibilityLabel("Maintenir pour enregistrer un message vocal")
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !holdStarted else { return }
                        holdStarted = true
                        focused = false
                        Task { await recorder.start() }
                    }
                    .onEnded { _ in
                        holdStarted = false
                        finishVoiceRecording()
                    })
            }
            Button(action: send) {
                if sending { ProgressView().tint(.white).frame(width: 42, height: 42) } else {
                    Image(systemName: "paperplane.fill").font(.system(size: 17)).foregroundStyle(.white)
                        .frame(width: 42, height: 42).background(Nova.gradient, in: Circle())
                }
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
            .accessibilityLabel("Envoyer")
        }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private func finishVoiceRecording() {
        // Hold released before recording actually started (permission still pending):
        // cancel that start instead of letting it record with nobody holding the button.
        guard recorder.phase == .recording else { recorder.cancelPendingStart(); return }
        recorder.stop()
        guard recorder.phase == .recorded, let file = recorder.file else { return }
        let duration = recorder.elapsed
        // DMOutbox owns the file from here (uploads it, then deletes the local copy).
        outbox.send(.audio(file, duration))
        Haptics.tap()
    }

    private func refreshLegacyStoryReplies() async {
        guard let other, let uid = session.userId else { legacyStoryReplies = []; return }
        let sentRows = (try? await API.storyReplies(storyOwner: other.id, replier: uid)) ?? []
        let receivedRows = (try? await API.storyReplies(storyOwner: uid, replier: other.id)) ?? []
        legacyStoryReplies = sentRows + receivedRows
    }

    /// Best-effort legacy stream is isolated from the message channel: on an older server
    /// without migration 46, its failure cannot break ordinary chat Realtime.
    private func listenLegacyStoryReplies() async {
        guard let other, let uid = session.userId else { return }
        let channel = Supa.base.channel("legacy-story-replies-\(conversationId.uuidString.lowercased())-\(UUID().uuidString.prefix(6))")
        let sent = channel.postgresChange(InsertAction.self, schema: "public", table: "story_replies",
                                          filter: "user_id=eq.\(uid.uuidString.lowercased())")
        let received = channel.postgresChange(InsertAction.self, schema: "public", table: "story_replies",
                                              filter: "user_id=eq.\(other.id.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch {
            print("[NovaMeet] legacy Story reply Realtime unavailable: \(error)")
            return
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in sent { await self.refreshLegacyStoryReplies() } }
            group.addTask { for await _ in received { await self.refreshLegacyStoryReplies() } }
        }
        await channel.unsubscribe()
    }

    private func load() async {
        error = nil
        do {
            let recent = try await API.messagesPage(conversationId, limit: pageSize)
            messages = recent
            await refreshLegacyStoryReplies()
            hasMoreOlder = recent.count == pageSize
            callLog = (try? await API.calls(in: conversationId)) ?? []
            if other == nil, let conv = try? await API.conversation(conversationId) {
                groupTitle = conv.title ?? "Groupe"
                groupMembers = conv.conversationMembers.compactMap(\.profiles)
            }
            await refreshRead()
            if session.profile?.invisible != true { await API.markRead(conversationId) }
            if let uid = session.userId { await badges.refresh(userId: uid) }
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }

    /// Prepends the page just before the oldest loaded message (cursor on created_at).
    private func loadOlder() async {
        guard !loadingOlder, hasMoreOlder, let oldest = messages.first?.createdAt else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        do {
            let older = try await API.messagesPage(conversationId, before: oldest, limit: pageSize)
            let fresh = older.filter { o in !messages.contains { $0.id == o.id } }
            hasMoreOlder = older.count == pageSize
            if !fresh.isEmpty {
                prepending = true
                withAnimation(.spring(response: 0.3)) { messages.insert(contentsOf: fresh, at: 0) }
                try? await Task.sleep(for: .milliseconds(350))
                prepending = false
            }
        } catch {
            print("[NovaMeet] loadOlder failed: \(error)")
        }
    }

    private func refreshRead() async {
        guard let other else { return }
        let rows: [MemberReadRow]? = try? await Supa.client.from("conversation_members").select("user_id, last_read_at")
            .eq("conversation_id", value: conversationId.uuidString).eq("user_id", value: other.id.uuidString).execute().value
        otherReadAt = rows?.first?.lastReadAt
    }

    private func refreshMessageStates() async {
        for (index, current) in messages.enumerated() {
            guard let fresh = try? await API.message(current.id),
                  fresh.retractedAt != current.retractedAt else { continue }
            messages[index] = fresh
        }
    }

    private func retractStoryVoiceReply() {
        guard let message = messagePendingRetraction else { return }
        messagePendingRetraction = nil
        Task {
            do {
                try await API.retractMessage(message)
                await refreshMessageStates()
                toast.show("Réponse vocale supprimée pour tout le monde.")
            } catch { toast.error(error) }
        }
    }

    private func fetchNew() async {
        do {
            let fresh = try await API.messages(conversationId, after: messages.last?.createdAt)
            let new = fresh.filter { f in !messages.contains { $0.id == f.id } }
            if !new.isEmpty {
                withAnimation(.spring(response: 0.3)) { messages.append(contentsOf: new) }
                if new.contains(where: { $0.senderId != session.userId }) { Haptics.soft() }
            }
            if session.profile?.invisible != true { await API.markRead(conversationId) }
        } catch {
            print("[NovaMeet] fetchNew failed: \(error)")
        }
    }

    private func listen() async {
        let channel = Supa.base.channel("chat-\(conversationId.uuidString.lowercased())-\(UUID().uuidString.prefix(6))")
        let inserts = channel.postgresChange(InsertAction.self, schema: "public", table: "messages", filter: "conversation_id=eq.\(conversationId.uuidString.lowercased())")
        let messageUpdates = channel.postgresChange(UpdateAction.self, schema: "public", table: "messages", filter: "conversation_id=eq.\(conversationId.uuidString.lowercased())")
        let reads = channel.postgresChange(UpdateAction.self, schema: "public", table: "conversation_members", filter: "conversation_id=eq.\(conversationId.uuidString.lowercased())")
        let callChanges = channel.postgresChange(AnyAction.self, schema: "public", table: "calls", filter: "conversation_id=eq.\(conversationId.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch {
            print("[NovaMeet] chat realtime failed: \(error)")
            return
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in inserts { await fetchNew() } }
            group.addTask { for await _ in messageUpdates { await refreshMessageStates() } }
            group.addTask { for await _ in reads { await refreshRead() } }
            group.addTask { for await _ in callChanges { await refreshCalls() } }
        }
        await channel.unsubscribe()
    }

    private func send() {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        sending = true
        Task {
            do {
                try await API.send(conversationId, body: body)
                API.notifyPush(conversation: conversationId)
                draft = ""
                typing.sent()
                Haptics.tap()
                await fetchNew()
            } catch { toast.error(error) }
            sending = false
        }
    }

    private func openCamera(_ mode: CaptureMode) {
        focused = false
        cameraMode = mode
    }

    /// Gallery pick → local copy → review screen (nothing is uploaded before the user taps Envoyer).
    private func loadPicked(_ item: PhotosPickerItem) {
        loadingPick = true
        Task {
            defer { loadingPick = false }
            do {
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    guard let video = try await item.loadTransferable(type: PickedVideo.self) else {
                        throw NovaError("Impossible de lire cette vidéo.")
                    }
                    review = DMReview(draft: .video(video.url), fromCamera: false)
                } else {
                    review = DMReview(draft: .photo(try await item.loadUIImage()), fromCamera: false)
                }
            } catch {
                Haptics.error()
                toast.show((error as? NovaError)?.message ?? "Impossible d'ouvrir ce fichier. Réessayez.", error: true)
            }
        }
    }

    private func discard(_ draft: DMDraft) {
        if case .video(let url) = draft { try? FileManager.default.removeItem(at: url) }
    }

    private func report(_ reason: String) {
        guard let other else { return }
        Task {
            do { try await API.report(user: other.id, post: nil, reason: "Messagerie : \(reason)"); toast.show("Signalement envoyé.") }
            catch { toast.error(error) }
        }
    }

    private func block() {
        guard let other else { return }
        Task {
            do { try await API.block(other.id); toast.show("\(other.name) est bloqué."); dismiss() }
            catch { toast.error(error) }
        }
    }
}
