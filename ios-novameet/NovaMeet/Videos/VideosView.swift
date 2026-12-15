import SwiftUI
import AVKit

struct VideosView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast

    enum Filter: String, CaseIterable, Identifiable {
        case forYou = "Pour toi", following = "Abonnements", music = "Musique", travel = "Voyage", sport = "Sport", humour = "Humour"
        var id: String { rawValue }
        var tag: String? {
            switch self {
            case .music: "musique"
            case .travel: "voyage"
            case .sport: "sport"
            case .humour: "humour"
            default: nil
            }
        }
    }

    @State private var filter: Filter = .forYou
    @State private var videos: [Post] = []
    @State private var engagement = PostEngagement()
    @State private var loading = true
    @State private var error: String?
    @State private var current: UUID?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            content
            topOverlay
        }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: filter) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .novaContentPublished)) { _ in
            Task { await load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading && videos.isEmpty {
            ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error, videos.isEmpty {
            VStack(spacing: 12) {
                ErrorBanner(message: error)
                Button("Réessayer") { Task { await load() } }.foregroundStyle(Nova.cyan)
            }
            .padding(24).frame(maxHeight: .infinity)
        } else if videos.isEmpty {
            ZStack {
                NovaBackground()
                EmptyState(icon: "play.rectangle.on.rectangle",
                           title: filter == .following ? "Aucune vidéo de vos abonnements" : "Aucune vidéo pour l'instant",
                           message: filter.tag != nil ? "Publiez une vidéo avec #\(filter.tag!) pour lancer la tendance." : "Soyez le premier à publier une vidéo avec le bouton Créer.")
            }
        } else {
            GeometryReader { geo in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(videos) { video in
                            // Préchargement : seule la vidéo suivante a un lecteur en pause.
                            let isNextVideo: Bool = {
                                guard let ci = videos.firstIndex(where: { $0.id == current }), ci + 1 < videos.count else { return false }
                                return videos[ci + 1].id == video.id
                            }()
                            VideoPage(post: video, engagement: engagement, isActive: current == video.id, isNext: isNextVideo) {
                                withAnimation { videos.removeAll { $0.id == video.id || $0.userId == video.userId && video.userId != session.userId } }
                            }
                            .frame(width: geo.size.width, height: geo.size.height)
                            .id(video.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $current)
                .scrollIndicators(.hidden)
            }
            .ignoresSafeArea()
        }
    }

    private var topOverlay: some View {
        VStack(alignment: .leading, spacing: 12) {
            NovaHeaderMark().padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Filter.allCases) { f in
                        Button {
                            Haptics.soft()
                            filter = f
                        } label: {
                            Text(f.rawValue)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18).frame(height: 40)
                                .background {
                                    if filter == f {
                                        Capsule().fill(LinearGradient(colors: [Nova.cyan, Nova.blue, Nova.violet.opacity(0.9)], startPoint: .leading, endPoint: .trailing))
                                            .shadow(color: Nova.cyan.opacity(0.6), radius: 8)
                                    }
                                }
                                .glass(20)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 12)
        .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func load() async {
        loading = true
        error = nil
        do {
            var users: [UUID]? = nil
            if filter == .following { users = try await API.followingIds() }
            let list = try await API.videos(tag: filter.tag, onlyFrom: users)
            videos = list
            current = list.first?.id
            await engagement.load(for: list)
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }
}

struct VideoPage: View {
    let post: Post
    let engagement: PostEngagement
    let isActive: Bool
    /// Vrai pour la vidéo juste après celle qui joue : son lecteur est préchargé en pause.
    var isNext: Bool = false
    var onRemoved: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @State private var player: AVPlayer?
    @State private var looper: Any?
    @State private var loadTask: Task<Void, Never>?
    @State private var pausedForBackground = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var paused = false
    @State private var viewRecorded = false
    @State private var showComments = false
    @State private var showReport = false
    @State private var downloading = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            if let player {
                VideoLayer(player: player)
            }
            if paused {
                Image(systemName: "play.fill")
                    .font(.system(size: 50)).foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)
            HStack(alignment: .bottom, spacing: 12) {
                info
                Spacer(minLength: 8)
                actionColumn
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { engagement.forceLike(post, toast: toast) }
        .onTapGesture { togglePause() }
        .onChange(of: isActive, initial: true) { _, active in
            if active { start() } else if isNext { preload() } else { release() }
        }
        .onChange(of: isNext) { _, next in
            if !isActive {
                if next { preload() } else if player != nil { release() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                // Arrière-plan : pause sans perdre l'état « en lecture » choisi par l'utilisateur.
                if isActive, let player, player.rate != 0 { pausedForBackground = true }
                player?.pause()
            } else if pausedForBackground, isActive, !paused {
                pausedForBackground = false
                if let player { MediaAudio.register(player); player.play() }
            }
        }
        .onDisappear { release() }
        .sheet(isPresented: $showComments) {
            CommentsSheet(post: post) { d in engagement.commentDelta[post.id, default: 0] += d }
        }
        .confirmationDialog("Signaler cette vidéo", isPresented: $showReport, titleVisibility: .visible) {
            ForEach(ReportReason.all, id: \.self) { r in
                Button(r) {
                    Task {
                        do { try await API.report(user: post.userId, post: post.id, reason: r); toast.show("Signalement envoyé à la modération.") }
                        catch { toast.error(error) }
                    }
                }
            }
            Button("Bloquer @\(post.author?.username ?? "")", role: .destructive) {
                Task {
                    do { try await API.block(post.userId); toast.show("Utilisateur bloqué."); onRemoved() }
                    catch { toast.error(error) }
                }
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: Route.profile(post.userId)) {
                HStack(spacing: 10) {
                    Avatar(url: post.author?.avatarURL, name: post.author?.name ?? "", size: 46, ring: true)
                    Text("@\(post.author?.username ?? "")").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    if let a = post.author { RoleBadgeView(userId: a.id, verified: a.isVerified, size: 16) }
                }
            }
            .buttonStyle(.plain)
            if !post.caption.isEmpty { CaptionText(text: post.caption).lineLimit(3) }
            Text("\(compactCount(post.viewCount + (viewRecorded ? 1 : 0))) vues")
                .font(.subheadline).foregroundStyle(Nova.secondary)
        }
        .shadow(color: .black.opacity(0.6), radius: 4)
    }

    private var actionColumn: some View {
        VStack(spacing: 12) {
            let liked = engagement.liked.contains(post.id)
            circleAction(liked ? "heart.fill" : "heart", compactCount(engagement.likeCount(post)), tint: liked ? Nova.pink : .white) {
                engagement.toggleLike(post, toast: toast)
            }
            circleAction("bubble.left", compactCount(engagement.commentCount(post))) { showComments = true }
            PostShareMenu(post: post, column: true)
            circleAction(engagement.saved.contains(post.id) ? "bookmark.fill" : "bookmark", "Favori", tint: engagement.saved.contains(post.id) ? Nova.cyan : .white) {
                engagement.toggleSave(post, toast: toast)
            }
            if post.allowDownload || post.userId == session.userId {
                circleAction(downloading ? "hourglass" : "arrow.down.to.line", "Enregistrer") { download() }
                    .disabled(downloading)
            }
            if post.userId != session.userId {
                circleAction("ellipsis", "Plus") { showReport = true }
            }
        }
    }

    private func circleAction(_ icon: String, _ label: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button { action() } label: { actionLabel(icon, label, tint: tint) }
            .buttonStyle(PressableStyle())
    }

    private func actionLabel(_ icon: String, _ label: String, tint: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 22, weight: .medium)).foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
        }
        .frame(width: 70, height: 70)
        .glass(35)
        .accessibilityElement(children: .combine)
    }

    /// Crée le lecteur uniquement pour la vidéo visible (lecture) ou suivante (préchargement en pause).
    /// Le chargement d'URL est annulé dès que la page sort de ces deux cas.
    private func loadPlayer(autoplay: Bool) {
        guard let ref = post.media else { return }
        if player != nil {
            if autoplay { startPlayback() }
            return
        }
        // Chargement déjà en cours : à la fin, il jouera si la page est devenue active.
        guard loadTask == nil else { return }
        loadTask = Task { @MainActor in
            defer { loadTask = nil }
            do {
                let url = try await MediaURLStore.shared.url(for: ref)
                guard !Task.isCancelled, player == nil, isActive || isNext else { return }
                makePlayer(url)
                if isActive {
                    startPlayback()
                }
            } catch {
                if isActive, !Task.isCancelled { toast.error(NovaError("Impossible de lire cette vidéo.")) }
            }
        }
    }

    private func start() { loadPlayer(autoplay: true) }

    private func preload() {
        // Lecteur créé en pause pour la vidéo suivante ; aucun son, aucune lecture.
        if player == nil { loadPlayer(autoplay: false) }
    }

    private func makePlayer(_ url: URL) {
        let item = AVPlayerItem(url: url)
        // Buffer raisonnable : assez pour démarrer vite, sans gonfler la mémoire sur les longues vidéos.
        item.preferredForwardBufferDuration = 5
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = false
        looper = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak p] _ in
            MainActor.assumeIsolated {
                guard let p, p.currentItem === item, MediaAudio.activePlayer === p else { return }
                p.seek(to: .zero)
                p.play()
            }
        }
        player = p
    }

    private func startPlayback() {
        paused = false
        // Audible through the speaker even after a call/camera left `.playAndRecord` behind,
        // and exclusive: starting here pauses any other video/voice playback.
        if let player { MediaAudio.register(player) }
        player?.play()
        if !viewRecorded {
            viewRecorded = true
            Task { await API.recordView(post.id) }
        }
    }

    /// Hors écran (ni visible ni suivante) : pause, annulation du chargement et libération
    /// complète du lecteur + de l'observateur de fin de lecture (auparavant conservés).
    private func release() {
        loadTask?.cancel()
        loadTask = nil
        MediaAudio.stopPlayer(player)
        if let looper { NotificationCenter.default.removeObserver(looper) }
        looper = nil
        player = nil
        pausedForBackground = false
    }

    private func stop() {
        player?.pause()
    }

    private func togglePause() {
        guard let player else { return }
        paused.toggle()
        if paused { player.pause() } else { MediaAudio.register(player); player.play() }
        Haptics.soft()
    }

    private func download() {
        guard let ref = post.media else { return }
        downloading = true
        Task {
            do {
                let url = try await MediaURLStore.shared.url(for: ref)
                try await PhotoLibrarySaver.save(remote: url, isVideo: true)
                toast.show("Vidéo enregistrée dans Photos.")
            } catch { toast.error(error) }
            downloading = false
        }
    }
}

/// AVPlayerLayer showing the whole clip (neutral bands), without system playback controls.
struct VideoLayer: UIViewRepresentable {
    let player: AVPlayer
    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.player = player
        return v
    }
    func updateUIView(_ uiView: PlayerView, context: Context) {
        uiView.playerLayer.player = player
    }
}
