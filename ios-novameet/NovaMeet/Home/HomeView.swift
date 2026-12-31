import SwiftUI
import PhotosUI

struct StoryGroup: Identifiable, Hashable {
    let userId: UUID
    let author: Profile?
    var stories: [Story]
    var id: UUID { userId }
}

struct HomeView: View {
    @Environment(AppSession.self) private var session
    @Environment(Router.self) private var router
    @Environment(BadgeCenter.self) private var badges
    @Environment(ToastCenter.self) private var toast

    @State private var posts: [Post] = []
    @State private var groups: [StoryGroup] = []
    @State private var runningLives: [LiveRow] = []
    @State private var engagement = PostEngagement()
    @State private var loading = true
    @State private var loadingMore = false
    @State private var reachedEnd = false
    @State private var error: String?
    @State private var viewer: StoryViewerContext?
    @State private var showStoryPicker = false
    private var uploadingStory: Bool { StoryPublisher.shared.uploading }
    @State private var scope: FeedScope = .all

    enum FeedScope: String, CaseIterable, Identifiable {
        case all = "Tout", borderless = "Au-delà des frontières"
        var id: String { rawValue }
        var icon: String { self == .all ? "sparkles" : "globe.europe.africa.fill" }
    }

    var body: some View {
        ZStack {
            NovaBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header
                    Text("Accueil")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                    storiesRow
                    passportEntry
                    scopePicker
                    feed
                }
                .padding(.bottom, 110)
            }
            .refreshable { await load(); await refreshRunningLives() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .miniNovaTip(.home)
        .task {
            if posts.isEmpty { await load() }
            await refreshRunningLives()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { break }
                await refreshRunningLives()
            }
        }
        .onChange(of: scope) { _, _ in Task { await reloadFeed() } }
        .fullScreenCover(item: $viewer) { ctx in
            StoryViewer(groups: ctx.groups, startIndex: ctx.index) { Task { await loadStories() } }
        }
        .fullScreenCover(isPresented: $showStoryPicker) {
            CameraCaptureView(initialMode: .photo, purpose: .story) { draft, visibility in
                Task { await publishStory(draft, visibility: visibility ?? "public") }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .novaContentPublished)) { _ in
            Task { await load() }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 12) {
            topBar
            searchRow
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            NovaHeaderMark()
            Spacer()
            NavigationLink(value: Route.novaWorld) {
                Text("NOVAWORLD")
                    .font(.system(size: 14, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 38)
                    .background(LinearGradient(colors: [Nova.cyan.opacity(0.9), Nova.blue, Nova.violet], startPoint: .leading, endPoint: .trailing), in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                    .shadow(color: Nova.cyan.opacity(0.5), radius: 10)
            }
            .buttonStyle(PressableStyle())
            .onAppear { MiniNovaCoach.shared.request(.novaWorld) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var searchRow: some View {
            HStack(spacing: 10) {
                NavigationLink(value: Route.search) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                        Text("Rechercher des personnes, villes, #tags")
                            .lineLimit(1)
                        Spacer()
                    }
                    .font(.subheadline)
                    .foregroundStyle(Nova.secondary)
                    .padding(.horizontal, 14).frame(height: 42)
                    .glass(21)
                }
                NavigationLink(value: Route.games) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [Nova.cyan, Nova.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 42, height: 42)
                        .glass(21)
                        .overlay(Circle().strokeBorder(LinearGradient(colors: [Nova.violet.opacity(0.8), Nova.blue.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2))
                        .shadow(color: Nova.violet.opacity(0.45), radius: 8)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("NovaGames")
                NavigationLink(value: Route.notifications) {
                    Image(systemName: "bell")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .glass(21)
                        .overlay(alignment: .topTrailing) {
                            if badges.unreadNotifications > 0 {
                                Text(badges.unreadNotifications > 9 ? "9+" : "\(badges.unreadNotifications)")
                                    .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                                    .background(Nova.pink, in: Capsule())
                                    .offset(x: 4, y: -4)
                            }
                        }
                }
                .accessibilityLabel("Notifications, \(badges.unreadNotifications) non lues")
                NavigationLink(value: Route.friends) {
                    Image(systemName: "person.fill.badge.plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [Nova.cyan, Nova.blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 42, height: 42)
                        .glass(21)
                        .overlay(Circle().strokeBorder(LinearGradient(colors: [Nova.blue.opacity(0.8), Nova.cyan.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2))
                        .shadow(color: Nova.cyan.opacity(0.45), radius: 8)
                        .overlay(alignment: .topTrailing) {
                            if badges.pendingFriendRequests > 0 {
                                Text(badges.pendingFriendRequests > 9 ? "9+" : "\(badges.pendingFriendRequests)")
                                    .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                                    .background(Nova.danger, in: Capsule())
                                    .offset(x: 4, y: -4)
                            }
                        }
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(badges.pendingFriendRequests > 0 ? "Amis, \(badges.pendingFriendRequests) demande(s) en attente" : "Amis")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
    }

    // MARK: Stories

    /// Directs bubble stays alongside Stories even when nobody is broadcasting.
    /// Its label is literal, visible text (not an icon-only affordance).
    private var liveBubble: some View {
        NavigationLink(value: Route.live) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [Nova.pink, Nova.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2)
                        VStack(spacing: 3) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 20, weight: .bold))
                            Text(LiveBubbleCopy.title)
                                .font(.system(size: 14, weight: .black, design: .rounded))
                                .tracking(0.5)
                        }
                        .foregroundStyle(.white)
                    }
                    .frame(width: 82, height: 82)
                    .shadow(color: Nova.pink.opacity(0.35), radius: 8)

                    if !runningLives.isEmpty {
                        Text(runningLives.count > 9 ? "9+" : "\(runningLives.count)")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(minWidth: 20, minHeight: 20)
                            .background(Nova.danger, in: Circle())
                            .overlay(Circle().strokeBorder(Nova.bg, lineWidth: 2))
                            .offset(x: 2, y: -2)
                    }
                }
                Text("Directs")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .frame(width: 82)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LiveBubbleCopy.accessibilityLabel(liveCount: runningLives.count))
    }

    private var myGroup: StoryGroup? { groups.first { $0.userId == session.userId } }
    private var otherGroups: [StoryGroup] { groups.filter { $0.userId != session.userId } }

    private var storiesRow: some View {
        let myLive = session.userId.flatMap { LiveStoryBadgePolicy.live(for: $0, in: runningLives) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                liveBubble
                VStack(spacing: 6) {
                    ZStack(alignment: .bottomTrailing) {
                        Button {
                            if let myGroup, let i = groups.firstIndex(of: myGroup) {
                                viewer = StoryViewerContext(groups: groups, index: i)
                            } else {
                                showStoryPicker = true
                            }
                        } label: {
                            Avatar(url: session.profile?.avatarURL, name: session.profile?.name ?? "", size: 82, ring: myGroup != nil)
                                .overlay(alignment: .bottom) {
                                    if myLive != nil {
                                        Text("LIVE")
                                            .font(.system(size: 10, weight: .black, design: .rounded))
                                            .tracking(0.6)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8).padding(.vertical, 3)
                                            .background(Nova.pink, in: Capsule())
                                            .overlay(Capsule().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                                            .shadow(color: Nova.pink.opacity(0.8), radius: 6)
                                            .offset(y: 4)
                                    }
                                }
                                .overlay {
                                    if uploadingStory { ProgressView().tint(.white).frame(width: 82, height: 82).background(.black.opacity(0.4), in: Circle()) }
                                }
                                .accessibilityLabel(myLive == nil ? "Ma story" : "LIVE en cours, toucher pour ouvrir ma story")
                        }
                        Button { showStoryPicker = true } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Nova.gradient, in: Circle())
                                .overlay(Circle().strokeBorder(Nova.bg, lineWidth: 3))
                        }
                        .accessibilityLabel("Ajouter une story")
                    }
                    .buttonStyle(.plain)
                    Text("Ma story").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                }
                ForEach(otherGroups) { group in
                    let live = LiveStoryBadgePolicy.live(for: group.userId, in: runningLives)
                    Button {
                        if let live {
                            router.home.append(.liveRoom(live.id))
                        } else if let i = groups.firstIndex(of: group) {
                            viewer = StoryViewerContext(groups: groups, index: i)
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Avatar(url: group.author?.avatarURL, name: group.author?.name ?? "?", size: 82, ring: true)
                                .overlay(alignment: .bottom) {
                                    if live != nil {
                                        Text("LIVE")
                                            .font(.system(size: 10, weight: .black, design: .rounded))
                                            .tracking(0.6)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8).padding(.vertical, 3)
                                            .background(Nova.pink, in: Capsule())
                                            .overlay(Capsule().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                                            .shadow(color: Nova.pink.opacity(0.8), radius: 6)
                                            .offset(y: 4)
                                    }
                                }
                                .accessibilityLabel(live == nil ? "Story de \(group.author?.name ?? "membre")" : "LIVE en cours de \(group.author?.name ?? "membre"), toucher pour rejoindre")
                            Text(group.author?.firstName ?? group.author?.username ?? "")
                                .font(.system(size: 14, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                                .frame(maxWidth: 86)
                        }
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: Passeport

    private var passportEntry: some View {
        NavigationLink(value: Route.passport) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Nova.cyan.opacity(0.35), Nova.violet.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "globe.europe.africa.fill")
                        .font(.system(size: 24)).foregroundStyle(Nova.cyan)
                        .symbolEffect(.pulse, options: .repeating.speed(0.3))
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Passeport").font(.headline).foregroundStyle(.white)
                    Text("Qui est éveillé dans le monde, échange linguistique, pays de la communauté")
                        .font(.caption).foregroundStyle(Nova.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                if let me = session.profile { Text(me.flag).font(.title2) }
                Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
            }
            .padding(14)
            .glass(22, glow: true)
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, 12)
    }

    /// Pays utilisé par « Au-delà des frontières ». Le pays du profil quand il est renseigné,
    /// sinon celui de l'appareil : un profil sans pays (cas du compte OWNER) ne désactive plus
    /// la fonctionnalité, qui reste cliquable et filtre sur le pays réel de l'appareil.
    private var bordersCountry: String {
        let profileCountry = (session.profile?.country ?? "").trimmingCharacters(in: .whitespaces)
        if !profileCountry.isEmpty { return profileCountry.uppercased() }
        if let region = Locale.current.region?.identifier, region.count == 2 { return region.uppercased() }
        return ""
    }

    /// Toujours vrai : la fonctionnalité est accessible à tous les comptes, OWNER compris.
    private var canFilterBorders: Bool { true }

    private var scopePicker: some View {
        HStack(spacing: 8) {
            ForEach(FeedScope.allCases) { s in
                Button {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.3)) { scope = s }
                } label: {
                    Label(s.rawValue, systemImage: s.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(scope == s ? .white : Nova.secondary)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background {
                            if scope == s { Capsule().fill(Nova.gradient) } else { Capsule().fill(Color.white.opacity(0.06)) }
                        }
                }
                .buttonStyle(PressableStyle())
                .disabled(s == .borderless && !canFilterBorders)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
    }

    // MARK: Feed

    @ViewBuilder
    private var feed: some View {
        if loading && posts.isEmpty {
            ProgressView().tint(Nova.secondary).frame(maxWidth: .infinity).padding(.top, 60)
        } else if let error, posts.isEmpty {
            VStack(spacing: 12) {
                ErrorBanner(message: error)
                Button("Réessayer") { Task { await load() } }.foregroundStyle(Nova.cyan)
            }
            .padding(.horizontal, 16)
        } else if posts.isEmpty {
            if scope == .borderless {
                EmptyState(icon: "globe", title: "Aucune publication d'un autre pays", message: "Explorez le Passeport pour découvrir des membres du monde entier.")
            } else {
                EmptyState(icon: "sparkles", title: "Votre fil est vide", message: "Publiez votre première photo avec le bouton Créer ou cherchez des personnes à suivre.")
            }
        } else {
            ForEach(posts) { post in
                PostCard(post: post, engagement: engagement) {
                    withAnimation { posts.removeAll { $0.id == post.id || ($0.userId == post.userId && post.userId != session.userId) } }
                }
                .padding(.horizontal, 12)
                .onAppear {
                    if post.id == posts.last?.id { Task { await loadMore() } }
                }
            }
            if loadingMore { ProgressView().tint(Nova.secondary).frame(maxWidth: .infinity) }
        }
    }

    private func fetchPage(before: Post? = nil) async throws -> [Post] {
        if scope == .borderless {
            let country = bordersCountry
            if !country.isEmpty {
                return try await API.borderlessFeed(excluding: country, before: before?.createdAt, beforeId: before?.id)
            }
        }
        return try await API.feed(before: before?.createdAt, beforeId: before?.id)
    }

    private func reloadFeed() async {
        error = nil
        loading = true
        posts = []
        do {
            let fresh = try await fetchPage()
            posts = fresh
            reachedEnd = fresh.count < 30
            await engagement.load(for: fresh)
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }

    private func load() async {
        error = nil
        await loadStories()
        do {
            let fresh = try await fetchPage()
            posts = fresh
            reachedEnd = fresh.count < 30
            await engagement.load(for: fresh)
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }

    private func loadMore() async {
        guard !loadingMore, !reachedEnd, let last = posts.last else { return }
        loadingMore = true
        do {
            let more = try await fetchPage(before: last)
            reachedEnd = more.count < 30
            posts.append(contentsOf: more.filter { m in !posts.contains { $0.id == m.id } })
            await engagement.load(for: more)
        } catch {
            toast.error(error)
        }
        loadingMore = false
    }

    private func loadStories() async {
        do {
            let stories = try await API.activeStories()
            var order: [UUID] = []
            var map: [UUID: StoryGroup] = [:]
            for s in stories {
                if map[s.userId] == nil { order.append(s.userId); map[s.userId] = StoryGroup(userId: s.userId, author: s.author, stories: []) }
                map[s.userId]?.stories.append(s)
            }
            var result = order.compactMap { map[$0] }
            if let me = session.userId, let i = result.firstIndex(where: { $0.userId == me }) {
                let mine = result.remove(at: i)
                result.insert(mine, at: 0)
            }
            groups = result
        } catch {
            print("[NovaMeet] stories failed: \(error)")
        }
    }

    private func refreshRunningLives() async {
        do {
            runningLives = try await API.runningLives().filter(\.isLive)
        } catch {
            // Keep the last known server state on transient read failures; the room
            // itself revalidates status on entry and the next poll refreshes the badge.
            print("[NovaMeet] live story badge refresh failed")
        }
    }

    private func publishStory(_ draft: DMDraft, visibility: String) async {
        await StoryPublisher.shared.publish(draft, visibility: visibility, userId: session.userId, toast: toast)
    }
}

/// Resolves Story-bubble badges exclusively from rows returned by the server's live query.
enum LiveStoryBadgePolicy {
    static func live(for hostId: UUID, in lives: [LiveRow]) -> LiveRow? {
        lives.first { $0.hostId == hostId && $0.isLive }
    }
}

struct StoryViewerContext: Identifiable {
    let id = UUID()
    let groups: [StoryGroup]
    let index: Int
}

extension Notification.Name {
    static let novaContentPublished = Notification.Name("novaContentPublished")
}


enum LiveBubbleCopy {
    static let title = "LIVE"

    static func accessibilityLabel(liveCount: Int) -> String {
        liveCount == 0 ? "LIVE, découvrir les directs et lancer le vôtre" : "LIVE, découvrir les directs, \(liveCount) diffusion(s) en cours"
    }
}
