import SwiftUI
import AVFoundation

enum ProfileTab: String, CaseIterable, Identifiable {
    case posts = "Publications", videos = "Vidéos", saved = "Enregistrées"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .posts: "square.grid.3x3"
        case .videos: "play.rectangle"
        case .saved: "bookmark"
        }
    }
}

struct MyProfileView: View {
    @Environment(AppSession.self) private var session
    var body: some View {
        Group {
            if let profile = session.profile {
                ProfileScreen(profile: profile, isMe: true)
            } else if let err = session.profileError {
                ZStack {
                    NovaBackground()
                    VStack(spacing: 12) {
                        ErrorBanner(message: err)
                        Button("Réessayer") { Task { await session.loadProfile() } }.foregroundStyle(Nova.cyan)
                    }.padding(20)
                }
            } else {
                ZStack { NovaBackground(); ProgressView().tint(Nova.secondary) }
                    .task { await session.loadProfile() }
            }
        }
    }
}

struct UserProfileView: View {
    let userId: UUID
    @Environment(AppSession.self) private var session
    @State private var profile: Profile?
    @State private var error: String?

    var body: some View {
        ZStack {
            if let profile {
                ProfileScreen(profile: profile, isMe: profile.id == session.userId)
            } else {
                NovaBackground()
                if let error {
                    ErrorBanner(message: error).padding(20)
                } else {
                    ProgressView().tint(Nova.secondary)
                }
            }
        }
        .task {
            do {
                profile = try await API.profile(userId)
                if profile == nil { error = "Ce profil n'existe plus ou n'est pas accessible." }
            } catch { self.error = friendlyMessage(error) }
        }
    }
}

struct ProfileScreen: View {
    let profile: Profile
    let isMe: Bool

    @Environment(AppSession.self) private var session
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @State private var stats = API.Stats()
    @State private var tab: ProfileTab = .posts
    @State private var posts: [Post] = []
    @State private var saved: [Post] = []
    @State private var profilePostOffset = 0
    @State private var collaboratorOffset = 0
    @State private var hasMoreProfilePosts = false
    @State private var hasMoreCollaboratorPosts = false
    @State private var loadingMoreProfilePosts = false
    @State private var loading = true
    @State private var error: String?
    @State private var following = false
    @State private var followBusy = false
    @State private var opening = false
    @State private var showReport = false
    @State private var confirmBlock = false
    @State private var showSwitcher = false
    @State private var roles = RoleCenter.shared

    /// The OWNER account and the official profiles it manages share one sign-in (Instagram-style switcher).
    private var canSwitch: Bool { isMe && (roles.isOwner || session.userId != session.accountId) }

    private var tabs: [ProfileTab] { isMe ? ProfileTab.allCases : [.posts, .videos] }

    private var shown: [Post] {
        switch tab {
        case .posts: posts.filter { !$0.isVideo }
        case .videos: posts.filter(\.isVideo)
        case .saved: saved
        }
    }

    private var hasMoreProfileContent: Bool {
        tab != .saved && (hasMoreProfilePosts || hasMoreCollaboratorPosts)
    }

    private let profilePageSize = 60

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.7)
            ScrollView {
                VStack(spacing: 16) {
                    banner
                    identity
                    statsRow
                    buttons
                    if isMe {
                        NavigationLink { GameHistoryView() } label: {
                            Label("Historique de mes parties", systemImage: "clock.arrow.circlepath")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).padding(13).glass(18)
                        }
                        .buttonStyle(.plain).padding(.horizontal, 16)
                    }
                    if isMe, session.accountId != nil, session.userId == session.accountId {
                        FounderEnvelopeCard().padding(.horizontal, 16)
                    }
                    HighlightsRowView(userId: profile.id)
                    tabPicker
                    grid
                }
                .padding(.bottom, 110)
            }
            .ignoresSafeArea(edges: .top)
            .refreshable { await load() }
        }
        .navigationTitle(isMe ? "" : "@\(profile.username)")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if canSwitch {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSwitcher = true } label: {
                        Image(systemName: "person.2.crop.square.stack.fill").foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Changer de profil")
                }
            }
            if isMe {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Route.settings) {
                        Image(systemName: "gearshape.fill").foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Paramètres")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ShareLink(item: "@\(profile.username) sur NovaMeet") { Label("Partager le profil", systemImage: "square.and.arrow.up") }
                        Button("Signaler", systemImage: "flag") { showReport = true }
                        Button("Bloquer", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(.ultraThinMaterial, in: Circle())
                    }
                }
            }
        }
        .confirmationDialog("Signaler @\(profile.username)", isPresented: $showReport, titleVisibility: .visible) {
            ForEach(ReportReason.all, id: \.self) { r in
                Button(r) {
                    Task {
                        do { try await API.report(user: profile.id, post: nil, reason: r); toast.show("Signalement envoyé à la modération.") }
                        catch { toast.error(error) }
                    }
                }
            }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Bloquer @\(profile.username)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Bloquer", role: .destructive) {
                Task {
                    do { try await API.block(profile.id); following = false; toast.show("@\(profile.username) est bloqué.") }
                    catch { toast.error(error) }
                }
            }
        } message: { Text("Vous ne verrez plus son contenu et il ne pourra plus vous contacter.") }
        .task(id: profile.id) { await load() }
        .task(id: profile.id) {
            if isMe { await roles.refresh(accountId: session.accountId) } else { await API.recordProfileVisit(profile.id) }
        }
        .sheet(isPresented: $showSwitcher) { IdentitySwitcherSheet() }
        .onReceive(NotificationCenter.default.publisher(for: .novaContentPublished)) { _ in Task { await load() } }
    }

    private var banner: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let url = profile.bannerURL {
                    RemoteImage(url: url)
                } else {
                    LinearGradient(colors: [Nova.blue.opacity(0.7), Nova.violet.opacity(0.6), Nova.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay { NovaMark(size: 120, animated: false).opacity(0.25) }
                }
            }
            .frame(height: 210)
            .frame(maxWidth: .infinity)
            .clipped()
            .overlay(LinearGradient(colors: [.clear, Nova.bg], startPoint: .center, endPoint: .bottom))
            Avatar(url: profile.avatarURL, name: profile.name, size: 116, ring: true)
                .shadow(color: Nova.cyan.opacity(0.4), radius: 16)
                .overlay(alignment: .top) { ProfileCrownView(userId: profile.id).offset(y: -26) }
                .offset(y: 50)
        }
        .padding(.bottom, 50)
    }

    private var identity: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(profile.name).font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .layoutPriority(1)
                RoleBadgeView(userId: profile.id, verified: profile.isVerified, size: 20)
                    .fixedSize()
                if profile.isPrivate { Image(systemName: "lock.fill").foregroundStyle(Nova.secondary).accessibilityLabel("Compte privé") }
            }
            if canSwitch {
                Button { showSwitcher = true } label: {
                    HStack(spacing: 4) {
                        Text("@\(profile.username)")
                        Image(systemName: "chevron.down.circle.fill")
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                }
                .accessibilityLabel("Changer de profil, profil actuel @\(profile.username)")
            } else {
                Text("@\(profile.username)").font(.subheadline).foregroundStyle(Nova.secondary)
            }
            if isMe && roles.isFounder && session.userId == session.accountId {
                NavigationLink(value: Route.founderSpace) {
                    Label("Espace fondateur", systemImage: "crown.fill")
                        .font(.footnote.weight(.bold)).foregroundStyle(Nova.founderBg)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Nova.founderGold, in: Capsule())
                }
                .buttonStyle(PressableStyle())
                .padding(.top, 2)
            }
            if let bio = profile.bio, !bio.isEmpty {
                Text(bio).font(.body).foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal, 30).padding(.top, 4)
            }
            if let m = profile.profileMusic, !m.url.isEmpty {
                ProfileMusicButton(music: m).padding(.top, 4)
            }
            if let loc = profile.locationText {
                HStack(spacing: 5) {
                    Text(profile.flag)
                    Text(loc)
                }
                .font(.footnote).foregroundStyle(Nova.secondary)
            }
            if !isMe { LocalTimeChip(profile: profile).padding(.top, 4) }
            if !profile.spoken.isEmpty || !profile.learning.isEmpty {
                LanguageChips(spoken: profile.spoken, learning: profile.learning, highlight: exchangeLanguages)
                    .padding(.horizontal, 20).padding(.top, 6)
            }
            if !isMe, let text = exchangeText {
                Label(text, systemImage: "arrow.left.arrow.right.circle.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(LinearGradient(colors: [Nova.cyan.opacity(0.22), Nova.violet.opacity(0.22)], startPoint: .leading, endPoint: .trailing), in: Capsule())
                    .padding(.top, 4)
            }
        }
    }

    private var myProfile: Profile? { session.profile }
    private var theyLearnMine: [String] { isMe ? [] : profile.learning.filter { (myProfile?.spoken ?? []).contains($0) } }
    private var theyTeachMine: [String] { isMe ? [] : profile.spoken.filter { (myProfile?.learning ?? []).contains($0) } }
    private var exchangeLanguages: Set<String> { Set(theyLearnMine + theyTeachMine) }

    /// "Échange possible : vous parlez français, elle apprend le français".
    private var exchangeText: String? {
        var parts: [String] = []
        if !theyLearnMine.isEmpty { parts.append("apprend " + theyLearnMine.map(Borders.languageName).joined(separator: ", ")) }
        if !theyTeachMine.isEmpty { parts.append("parle " + theyTeachMine.map(Borders.languageName).joined(separator: ", ")) }
        guard !parts.isEmpty else { return nil }
        return "Échange possible : \(profile.firstName ?? profile.name) " + parts.joined(separator: " et ")
    }

    /// « Abonnés » et « Abonnements » ouvrent enfin la liste réelle des personnes.
    private var statsRow: some View {
        HStack(spacing: 0) {
            stat(stats.posts, "Publications")
            Divider().frame(height: 30).overlay(.white.opacity(0.15))
            NavigationLink {
                FollowListView(userId: profile.id, kind: .followers, isMe: isMe)
            } label: {
                stat(stats.followers, "Abonnés")
            }
            .buttonStyle(.plain)
            Divider().frame(height: 30).overlay(.white.opacity(0.15))
            NavigationLink {
                FollowListView(userId: profile.id, kind: .following, isMe: isMe)
            } label: {
                stat(stats.following, "Abonnements")
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 14)
        .glass(22)
        .padding(.horizontal, 16)
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(compactCount(n)).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(Nova.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: 10) {
            if isMe {
                NavigationLink(value: Route.editProfile) {
                    pill("Modifier le profil", icon: "pencil", filled: true)
                }
                ShareLink(item: "Retrouvez-moi sur NovaMeet : @\(profile.username)") {
                    pill("Partager", icon: "square.and.arrow.up", filled: false)
                }
            } else {
                Button(action: toggleFollow) {
                    pill(following ? "Abonné" : "Suivre", icon: following ? "checkmark" : "person.badge.plus", filled: !following, busy: followBusy)
                }
                .disabled(followBusy)
                Button(action: openChat) {
                    pill("Message", icon: "bubble.left.fill", filled: false, busy: opening)
                }
                .disabled(opening)
            }
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, 16)
    }

    private func pill(_ title: String, icon: String, filled: Bool, busy: Bool = false) -> some View {
        HStack(spacing: 6) {
            if busy { ProgressView().tint(.white) } else { Image(systemName: icon) }
            Text(title)
        }
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity).frame(height: 46)
        .background {
            if filled { Capsule().fill(Nova.gradient).shadow(color: Nova.violet.opacity(0.4), radius: 10) }
        }
        .glass(23)
    }

    private var tabPicker: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { t in
                Button {
                    withAnimation(.snappy) { tab = t }
                } label: {
                    VStack(spacing: 8) {
                        Label(t.rawValue, systemImage: t.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(tab == t ? .white : Nova.secondary)
                        Capsule().fill(tab == t ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Color.clear)).frame(height: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var grid: some View {
        if loading {
            ProgressView().tint(Nova.secondary).padding(.top, 30)
        } else if let error {
            ErrorBanner(message: error).padding(.horizontal, 16)
        } else if shown.isEmpty && !hasMoreProfileContent {
            EmptyState(icon: tab.icon, title: emptyTitle, message: isMe ? "Appuyez sur Créer pour publier." : "Rien à afficher pour le moment.")
        } else {
            if !shown.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(shown) { post in
                        NavigationLink(value: Route.post(post)) {
                            cell(post)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 3)
            }
            if hasMoreProfileContent {
                ProgressView().tint(Nova.secondary).padding(.vertical, 18)
                    .frame(maxWidth: .infinity)
                    .onAppear { Task { await loadMoreProfileContent() } }
                    .accessibilityLabel("Chargement des publications suivantes")
            }
        }
    }

    private var emptyTitle: String {
        switch tab {
        case .posts: "Aucune publication"
        case .videos: "Aucune vidéo"
        case .saved: "Rien d'enregistré"
        }
    }

    private func cell(_ post: Post) -> some View {
        Color.clear
            .aspectRatio(post.isVideo ? 0.62 : 1, contentMode: .fit)
            .overlay {
                if post.isVideo {
                    ZStack {
                        LinearGradient(colors: [Nova.blue.opacity(0.4), Nova.violet.opacity(0.4)], startPoint: .top, endPoint: .bottom)
                        Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                    }
                } else if post.kind == "text" {
                    ZStack {
                        LinearGradient(colors: [Nova.surface, Nova.blue.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Text(post.caption).font(.caption.weight(.semibold)).foregroundStyle(.white).padding(8).lineLimit(5)
                    }
                } else {
                    MediaImage(ref: post.media)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if post.isVideo {
                    Label(compactCount(post.viewCount), systemImage: "play").font(.caption2.bold()).foregroundStyle(.white).padding(6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func load() async {
        error = nil
        loading = true
        profilePostOffset = 0
        collaboratorOffset = 0
        hasMoreProfilePosts = false
        hasMoreCollaboratorPosts = false
        do {
            async let s = API.stats(profile.id)
            async let p = API.posts(by: profile.id, offset: 0, limit: profilePageSize)
            stats = try await s
            let firstPage = try await p
            profilePostOffset = firstPage.count
            hasMoreProfilePosts = firstPage.count == profilePageSize
            var all = firstPage

            // Les collaborations acceptées sont également paginées; la requête historique
            // était plafonnée à 60 et pouvait masquer les plus anciennes.
            let collabIds = (try? await API.collabPostIds(for: profile.id, offset: 0, limit: profilePageSize)) ?? []
            collaboratorOffset = collabIds.count
            hasMoreCollaboratorPosts = collabIds.count == profilePageSize
            if !collabIds.isEmpty, let collab = try? await API.posts(ids: collabIds) {
                let known = Set(all.map(\.id))
                all.append(contentsOf: collab.filter { !known.contains($0.id) })
            }
            posts = sortedProfilePosts(all)
            if isMe { saved = try await API.savedPosts() } else { following = try await API.isFollowing(profile.id) }
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }

    private func loadMoreProfileContent() async {
        guard !loading, !loadingMoreProfilePosts, hasMoreProfileContent, tab != .saved else { return }
        loadingMoreProfilePosts = true
        defer { loadingMoreProfilePosts = false }
        do {
            let own: [Post] = hasMoreProfilePosts
                ? try await API.posts(by: profile.id, offset: profilePostOffset, limit: profilePageSize)
                : []
            let collabIds: [UUID] = hasMoreCollaboratorPosts
                ? try await API.collabPostIds(for: profile.id, offset: collaboratorOffset, limit: profilePageSize)
                : []
            profilePostOffset += own.count
            collaboratorOffset += collabIds.count
            hasMoreProfilePosts = own.count == profilePageSize
            hasMoreCollaboratorPosts = collabIds.count == profilePageSize

            var additions = own
            if !collabIds.isEmpty, let collab = try? await API.posts(ids: collabIds) {
                additions.append(contentsOf: collab)
            }
            let known = Set(posts.map(\.id))
            posts = sortedProfilePosts(posts + additions.filter { !known.contains($0.id) })
        } catch {
            toast.error(error)
        }
    }

    private func sortedProfilePosts(_ values: [Post]) -> [Post] {
        values.sorted { a, b in
            switch (a.pinnedAt, b.pinnedAt) {
            case let (.some(x), .some(y)) where x != y: return x > y
            case (.some, .none): return true
            case (.none, .some): return false
            default: return a.createdAt > b.createdAt
            }
        }
    }

    private func toggleFollow() {
        let target = !following
        followBusy = true
        Task {
            do {
                try await API.setFollow(profile.id, on: target)
                following = target
                withAnimation { stats.followers += target ? 1 : -1 }
                Haptics.success()
            } catch { toast.error(error) }
            followBusy = false
        }
    }

    private func openChat() {
        opening = true
        Task {
            do {
                let conv = try await API.directConversation(with: profile.id)
                router.push(.chat(conv, profile))
            } catch { toast.error(error) }
            opening = false
        }
    }
}

struct PostDetailView: View {
    let post: Post
    @Environment(\.dismiss) private var dismiss
    @State private var engagement = PostEngagement()

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.6)
            ScrollView {
                PostCard(post: post, engagement: engagement) { dismiss() }
                    .padding(12)
            }
        }
        .navigationTitle("Publication")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await engagement.load(for: [post]) }
    }
}

struct HashtagView: View {
    let tag: String
    @State private var posts: [Post] = []
    @State private var engagement = PostEngagement()
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.6)
            ScrollView {
                LazyVStack(spacing: 14) {
                    if loading { ProgressView().tint(Nova.secondary).padding(.top, 40) }
                    if let error { ErrorBanner(message: error) }
                    if !loading && posts.isEmpty && error == nil {
                        EmptyState(icon: "number", title: "Aucune publication", message: "Personne n'a encore utilisé #\(tag).")
                    }
                    ForEach(posts) { p in
                        PostCard(post: p, engagement: engagement) { posts.removeAll { $0.id == p.id } }
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("#\(tag)")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task {
            do {
                posts = try await API.posts(hashtag: tag)
                await engagement.load(for: posts)
            } catch { self.error = friendlyMessage(error) }
            loading = false
        }
    }
}

/// Play/pause de la musique de profil (aucune lecture automatique, arrêt en quittant l'écran).
struct ProfileMusicButton: View {
    let music: ProfileMusic
    @State private var player: AVPlayer?
    @State private var playing = false

    var body: some View {
        Button {
            guard let url = URL(string: music.url) else { return }
            if player == nil { player = AVPlayer(url: url) }
            if playing { player?.pause() } else if let player { MediaAudio.register(player); player.play() }
            playing.toggle()
            Haptics.tap()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(music.title.isEmpty ? "Musique du profil" : music.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    if let a = music.artist, !a.isEmpty { Text(a).font(.caption).foregroundStyle(Nova.secondary).lineLimit(1) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(LinearGradient(colors: [Nova.cyan.opacity(0.22), Nova.violet.opacity(0.22)], startPoint: .leading, endPoint: .trailing), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(playing ? "Pause : \(music.title)" : "Écouter : \(music.title)")
        .onDisappear { MediaAudio.stopPlayer(player); playing = false; player = nil }
    }
}
