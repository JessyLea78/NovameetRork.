import SwiftUI

/// LIVE room on top of LiveEngine: real video tracks, real viewer count,
/// comments and free emoji reactions (no paid gifts).
struct LiveRoomView: View {
    let liveId: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toast
    @State private var engine = LiveEngine()
    @State private var comment = ""
    @State private var confirmEnd = false
    @State private var showFilters = false
    @State private var showInviteOptions = false
    @State private var showInvitePicker = false
    @State private var inviteRole = "viewer"

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            videoStage.ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.75)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)

            switch engine.phase {
            case .connecting:
                ProgressView("Connexion au LIVE…").tint(.white).foregroundStyle(.white)
            case .ended(let reason), .failed(let reason):
                VStack(spacing: 12) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 36)).foregroundStyle(Nova.secondary)
                    Text(reason).font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
                    Button("Retour") { dismiss() }.buttonStyle(.borderedProminent).tint(Nova.blue)
                }
                .padding()
            case .live:
                overlay
            }
        }
        .navigationBarBackButtonHidden(engine.phase == .live)
        .toolbar(.hidden, for: .navigationBar)
        .task { await engine.start(liveId: liveId) }
        .onDisappear { Task { await engine.stop() } }
        .sheet(isPresented: $showFilters) { filtersSheet }
        .confirmationDialog("Inviter au LIVE", isPresented: $showInviteOptions, titleVisibility: .visible) {
            Button("Inviter comme commentateur") { inviteRole = "viewer"; showInvitePicker = true }
            Button("Inviter comme co-animateur") { inviteRole = "cohost"; showInvitePicker = true }
            Button("Annuler", role: .cancel) {}
        }
        .sheet(isPresented: $showInvitePicker) {
            FriendPickerSheet(
                title: inviteRole == "cohost" ? "Co-animateur du LIVE" : "Commentateur du LIVE",
                actionTitle: "Inviter"
            ) { person in
                _ = try await API.inviteToLive(liveId, user: person.id, role: inviteRole)
                return inviteRole == "cohost"
                    ? "Invitation à co-animer envoyée à @\(person.username)"
                    : "Invitation à commenter envoyée à @\(person.username)"
            }
        }
        .alert("Terminer le LIVE ?", isPresented: $confirmEnd) {
            Button("Annuler", role: .cancel) {}
            Button("Terminer", role: .destructive) { Task { await engine.endLive() } }
        }
    }

    /// Hôte d'abord puis co-animateurs dans un ordre fixe : la disposition ne saute pas.
    private var stageMembers: [LiveParticipantRow] {
        engine.activeBroadcasters.sorted {
            if ($0.role == "host") != ($1.role == "host") { return $0.role == "host" }
            return $0.userId.uuidString < $1.userId.uuidString
        }
    }

    @ViewBuilder private var videoStage: some View {
        let members = stageMembers
        if members.isEmpty {
            NovaBackground(intensity: 0.6)
        } else if members.count <= 2 {
            VStack(spacing: 2) {
                ForEach(members) { m in stageTile(m) }
            }
        } else {
            VStack(spacing: 2) {
                HStack(spacing: 2) { ForEach(members.prefix(2)) { m in stageTile(m) } }
                HStack(spacing: 2) { ForEach(members.dropFirst(2)) { m in stageTile(m) } }
            }
        }
    }

    /// Une tuile par diffuseur : sa vidéo réelle, sinon son avatar avec la raison exacte
    /// (caméra coupée, connexion en cours ou interrompue) — jamais un écran noir muet.
    @ViewBuilder private func stageTile(_ m: LiveParticipantRow) -> some View {
        let isMe = m.userId == engine.myId
        let remoteCam = engine.remoteMediaState[m.userId]?.cam ?? true
        let reconnecting = engine.reconnectingPeers.contains(m.userId)
        ZStack(alignment: .bottomLeading) {
            if isMe, engine.cameraOn, let local = engine.localVideoTrack {
                VideoTrackView(track: local, mirror: true, fill: true)
            } else if !isMe, remoteCam, let track = engine.remoteVideoTracks[m.userId] {
                VideoTrackView(track: track, mirror: false, fill: true)
            } else {
                let p = engine.profiles[m.userId]
                ZStack {
                    NovaBackground(intensity: 0.5)
                    VStack(spacing: 10) {
                        Avatar(url: p?.avatarURL, name: p?.name ?? "?", size: 84, ring: true)
                        Text(tileStatus(isMe: isMe, remoteCam: remoteCam))
                            .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                }
            }
            if reconnecting {
                Label("Connexion interrompue, reconnexion…", systemImage: "wifi.exclamationmark")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                    .padding(6).background(Nova.amber.opacity(0.75), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            if stageMembers.count > 1 {
                Text("@\(engine.profiles[m.userId]?.username ?? "…")")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(8)
                    .padding(.bottom, 4)
            }
        }
        .clipped()
    }

    private func tileStatus(isMe: Bool, remoteCam: Bool) -> String {
        if isMe {
            if engine.cameraDenied { return "Caméra non autorisée" }
            if engine.cameraUnavailable { return "Aucune caméra disponible" }
            return "Votre caméra est désactivée"
        }
        return remoteCam ? "Connexion vidéo en cours…" : "Caméra désactivée"
    }

    private var overlay: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("LIVE")
                    .font(.caption.weight(.heavy))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Nova.pink, in: Capsule())
                Label("\(engine.viewerCount)", systemImage: "eye.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                Text(engine.live?.title ?? "")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                if engine.isBroadcaster {
                    Button { showInviteOptions = true } label: {
                        Image(systemName: "person.badge.plus").font(.headline)
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Inviter un commentateur ou un co-animateur")
                }
                Button {
                    if engine.isHost { confirmEnd = true } else { dismiss() }
                } label: {
                    Image(systemName: "xmark").font(.headline)
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(engine.isHost ? "Terminer le LIVE" : "Quitter le LIVE")
            }
            .foregroundStyle(.white)
            .padding(.horizontal)

            if engine.isBroadcaster && (engine.micDenied || engine.cameraDenied) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill")
                    Text(engine.micDenied && engine.cameraDenied
                         ? "Caméra et micro refusés : les spectateurs ne vous voient ni ne vous entendent."
                         : engine.micDenied ? "Micro refusé : les spectateurs ne vous entendent pas."
                         : "Caméra refusée : vous diffusez en audio seulement.")
                        .font(.footnote)
                    Button("Ouvrir les réglages") { PermissionGate.openSettings() }
                        .font(.footnote.weight(.bold)).buttonStyle(.borderless)
                }
                .foregroundStyle(.white)
                .padding(10).background(Nova.amber.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)
            }

            if let notice = engine.notice {
                Text(notice).font(.footnote).foregroundStyle(.white)
                    .padding(8).background(Nova.amber.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                    .onTapGesture { engine.clearNotice() }
            }

            Spacer()

            HStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(engine.comments.suffix(40)) { c in
                            Text("\(Text(engine.profiles[c.userId]?.username ?? "…").bold()) \(c.body)")
                                .font(.footnote).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                                .contextMenu { if c.userId != engine.myId { commentMenu(c) } }
                        }
                    }
                }
                .defaultScrollAnchor(.bottom)
                .frame(maxHeight: 220)

                ZStack(alignment: .bottom) {
                    ForEach(engine.floatingReactions, id: \.id) { r in
                        Text(r.emoji).font(.largeTitle)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .frame(width: 56, height: 200)
                .animation(.easeOut(duration: 0.6), value: engine.floatingReactions.count)
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LiveEngine.allReactions, id: \.self) { e in
                        Button { Haptics.tap(); Task { await engine.sendReaction(e) } } label: {
                            Text(e).font(.title3)
                                .frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }
                }
                .padding(.horizontal)
            }

            HStack(spacing: 10) {
                if engine.isBroadcaster {
                    controlButton(engine.micOn ? "mic.fill" : "mic.slash.fill", label: "Micro") { engine.toggleMic() }
                    controlButton(engine.cameraOn ? "video.fill" : "video.slash.fill", label: "Caméra") { engine.toggleCamera() }
                    controlButton(engine.look.isIdentity ? "sparkles" : "wand.and.stars", label: "Filtres") { showFilters = true }
                    if engine.canSwitchCamera {
                        controlButton("arrow.triangle.2.circlepath.camera", label: "Changer de caméra") { engine.switchCamera() }
                    }
                }
                if engine.live?.commentsEnabled == true && !engine.myCommentsMuted {
                    TextField("Commenter…", text: $comment)
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(.white)
                        .submitLabel(.send)
                        .onSubmit(send)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    private var filtersSheet: some View {
        VStack(spacing: 14) {
            Text("Filtres en direct").font(.headline).foregroundStyle(.white).padding(.top, 18)
            LookStrip(look: $engine.look)
            Text("Les filtres sont appliqués à la vidéo envoyée aux spectateurs.")
                .font(.caption).foregroundStyle(Nova.secondary).padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .background(Nova.bg)
        .presentationDetents([.height(300)])
        .preferredColorScheme(.dark)
    }

    private func controlButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            Image(systemName: icon).font(.headline).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }

    private func send() {
        let text = comment
        comment = ""
        Task { await engine.sendComment(text) }
    }

    /// Long press on a comment: host moderation (exclude, ban, mute) and report / block for everyone.
    @ViewBuilder private func commentMenu(_ c: LiveCommentRow) -> some View {
        if engine.isBroadcaster {
            Button("Inviter à rejoindre le LIVE", systemImage: "person.badge.plus") {
                Task {
                    do {
                        try await API.inviteToLive(liveId, user: c.userId, role: "viewer")
                        toast.show("Invitation LIVE envoyée")
                    } catch {
                        toast.error(error)
                    }
                }
            }
        }
        if engine.isHost {
            Button("Masquer ses commentaires", systemImage: "speaker.slash") { Task { await engine.moderate(c.userId, action: "mute_comments") } }
            Button("Exclure du LIVE", systemImage: "person.fill.xmark") { Task { await engine.moderate(c.userId, action: "remove") } }
            Button("Bannir du LIVE", systemImage: "hand.raised.fill", role: .destructive) { Task { await engine.moderate(c.userId, action: "ban") } }
        }
        Button("Signaler", systemImage: "flag") {
            Task { try? await API.report(user: c.userId, post: nil, reason: "LIVE : \(c.body.prefix(200))"); Haptics.tap() }
        }
        Button("Bloquer", systemImage: "nosign", role: .destructive) {
            Task { try? await API.block(c.userId); Haptics.tap() }
        }
    }
}
