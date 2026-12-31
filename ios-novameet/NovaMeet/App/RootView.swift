import SwiftUI
import Supabase

/// The brand intro plays once per process (cold launch only).
@MainActor
enum IntroGate {
    static var played = false
}

struct RootView: View {
    @Environment(AppSession.self) private var session
    @State private var introDone = IntroGate.played

    var body: some View {
        ZStack {
            content
            if !introDone {
                NovaIntroView { revealApp() }
                    .zIndex(10)
                    .transition(.opacity.combined(with: .scale(scale: 1.06)))
            }
        }
        .preferredColorScheme(.dark)
        .tint(Nova.cyan)
        // Links are handled here so e-mail links work even when signed out.
        .onOpenURL { url in route(url) }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { route(url) }
        }
        .sheet(isPresented: Binding(get: { session.recoveryPending }, set: { if !$0 { session.releaseHold() } })) {
            NewPasswordSheet()
                .interactiveDismissDisabled()
        }
        .alert("NovaMeet", isPresented: Binding(get: { session.authNotice != nil }, set: { if !$0 { session.authNotice = nil } })) {
            Button("OK", role: .cancel) { session.authNotice = nil }
        } message: {
            Text(session.authNotice ?? "")
        }
    }

    private func route(_ url: URL) {
        if url.scheme == "novameet", url.host == "share-import" {
            Task { @MainActor in
                do {
                    session.pendingSharedDraft = try SharedMediaImport.consume()
                    if session.pendingSharedDraft == nil {
                        session.authNotice = "Aucun média partagé n’a été trouvé. Réessayez depuis l’application source."
                    }
                } catch {
                    session.authNotice = friendlyMessage(error)
                }
            }
            return
        }
        if Supa.isAuthCallback(url) {
            Task { await session.handleAuthCallback(url) }
            return
        }
        if let referral = NovaLinks.referralCode(from: url) {
            if session.accountId == nil {
                // Capture before the login/signup UI. The server intent is minted immediately
                // before account creation and later bound to the new auth.users row.
                session.stageReferral(referral)
            } else {
                session.authNotice = "Le parrainage ne peut être attribué qu’à un nouveau compte. Aucun compteur n’a été modifié."
            }
            return
        }
        if let code = NovaLinks.inviteCode(from: url) { session.stageFounderInvite(code) }
        session.pendingLink = url
    }

    /// Session restore runs underneath the intro; hand over once it is ready (max ~2.5 s extra).
    private func revealApp() {
        IntroGate.played = true
        Task { @MainActor in
            var waited = 0
            while session.phase == .loading && waited < 25 {
                try? await Task.sleep(for: .milliseconds(100))
                waited += 1
            }
            withAnimation(.easeInOut(duration: 0.6)) { introDone = true }
        }
    }

    private var content: some View {
        ZStack {
            switch session.phase {
            case .loading:
                // Sur iPad, les écrans hors app principale restent en largeur lisible centrée.
                SplashView().frame(maxWidth: 720).frame(maxWidth: .infinity)
            case .misconfigured:
                MisconfiguredView().frame(maxWidth: 720).frame(maxWidth: .infinity)
            case .signedOut:
                LoginView()
                    .frame(maxWidth: 720).frame(maxWidth: .infinity)
                    .transition(.opacity)
            case .signedIn:
                MainTabView()
                    .transition(.opacity)
            }
        }
        .overlay { ToastOverlay() }
        .animation(.easeInOut(duration: 0.35), value: session.phase)
    }
}

struct SplashView: View {
    var body: some View {
        ZStack {
            NovaBackground()
            NovaLogo(markSize: 180)
        }
    }
}

struct MisconfiguredView: View {
    var body: some View {
        ZStack {
            NovaBackground()
            VStack(spacing: 24) {
                NovaLogo(markSize: 140, showSlogan: false)
                ErrorBanner(message: "NovaMeet n'arrive pas à joindre son serveur : la configuration de l'application est incomplète. Réessayez avec une version à jour de l'app.")
                    .padding(.horizontal, 24)
            }
        }
    }
}

nonisolated struct IDRow: Codable, Sendable { let id: UUID }

struct MainTabView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var roles = RoleCenter.shared
    @State private var router = Router()
    @State private var badges = BadgeCenter()
    @State private var calls = CallManager.shared
    @State private var push = PushCenter.shared

    var body: some View {
        @Bindable var router = router
        @Bindable var badges = badges
        // iPhone compact : exactement les 4 onglets et la barre personnalisée d'origine.
        // Largeur régulière (iPad) : barre latérale système (.sidebarAdaptable) avec les
        // sections LIVE, Jeux, Premium, Rewards, Paramètres et Centre OWNER (si OWNER).
        // Les libellés .tabItem alimentent la barre latérale ; sur compact la barre système
        // reste masquée, donc aucun changement visible sur iPhone.
        TabView(selection: $router.tab) {
            NavigationStack(path: $router.home) {
                IPadHomeLayout().novaDestinations()
            }
            .novaTabBarVisibility(hSize)
            .tabItem { Label("Accueil", systemImage: "house") }
            .tag(AppTab.home)

            NavigationStack(path: $router.videos) {
                IPadVideosLayout().novaDestinations()
            }
            .novaTabBarVisibility(hSize)
            .tabItem { Label("Vidéos", systemImage: "play.rectangle") }
            .tag(AppTab.videos)

            IPadMessagesLayout()
            .novaTabBarVisibility(hSize)
            .tabItem { Label("Messages", systemImage: "bubble.left") }
            .tag(AppTab.messages)

            NavigationStack(path: $router.profile) {
                IPadProfileLayout().novaDestinations()
            }
            .novaTabBarVisibility(hSize)
            .tabItem { Label("Profil", systemImage: "person") }
            .tag(AppTab.profile)

            NavigationStack(path: $router.live) {
                LiveHubView().novaDestinations()
            }
            .novaTabBarVisibility(hSize)
            .tabItem {
                Label("LIVE", systemImage: "dot.radiowaves.left.and.right")
                    .overlay(alignment: .topTrailing) {
                        if badges.activeLivesCount > 0 {
                            Text(badges.activeLivesCount > 9 ? "9+" : "\(badges.activeLivesCount)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(Nova.pink, in: Capsule())
                                .offset(x: 8, y: -6)
                        }
                    }
            }
            .tag(AppTab.live)

            if hSize == .regular {
                NavigationStack(path: $router.games) {
                    GamesHubView().novaDestinations()
                }
                .novaTabBarVisibility(hSize)
                .tabItem { Label("Jeux", systemImage: "gamecontroller") }
                .tag(AppTab.games)

                NavigationStack(path: $router.premium) {
                    FounderSpaceView().novaDestinations()
                }
                .novaTabBarVisibility(hSize)
                .tabItem { Label("Premium", systemImage: "crown") }
                .tag(AppTab.premium)

                NavigationStack(path: $router.rewards) {
                    NovaRewardsView().novaDestinations()
                }
                .novaTabBarVisibility(hSize)
                .tabItem { Label("Rewards", systemImage: "gift") }
                .tag(AppTab.rewards)

                if roles.isOwner {
                    NavigationStack(path: $router.owner) {
                        OwnerAdminView().novaDestinations()
                    }
                    .novaTabBarVisibility(hSize)
                    .tabItem { Label("Centre OWNER", systemImage: "gearshape.2") }
                    .tag(AppTab.owner)
                }

                IPadSettingsLayout()
                .novaTabBarVisibility(hSize)
                .tabItem { Label("Paramètres", systemImage: "gearshape") }
                .tag(AppTab.settings)
            }
        }
        .tabViewStyleIfRegular(hSize)
        .overlay(alignment: .bottom) {
            if router.tabBarVisible, hSize != .regular {
                NovaTabBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if hSize == .regular {
                // La barre latérale remplace la barre personnalisée ; le bouton Créer
                // (centre de la barre iPhone) devient un bouton flottant sur iPad.
                Button {
                    Haptics.tap()
                    router.showCreate = true
                } label: {
                    Label("Créer", systemImage: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20).frame(height: 48)
                        .background(Nova.gradient, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                        .shadow(color: Nova.cyan.opacity(0.5), radius: 10, x: -4)
                        .shadow(color: Nova.violet.opacity(0.5), radius: 10, x: 4)
                }
                .buttonStyle(PressableStyle())
                .padding(.bottom, 20)
                .accessibilityLabel("Créer une publication")
            }
        }
        .overlay(alignment: .top) { GameInviteBanner() }
        .overlay(alignment: .top) { RoomInviteBanner() }
        .miniNovaHost()
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: router.tabBarVisible)
        .sheet(isPresented: $router.showCreate, onDismiss: { router.pendingImportedDraft = nil }) {
            CreateSheet(initialDraft: router.pendingImportedDraft)
        }
        .onChange(of: session.pendingSharedDraft, initial: true) { _, draft in
            guard let draft else { return }
            router.tab = .home
            router.pendingImportedDraft = draft
            router.showCreate = true
            session.pendingSharedDraft = nil
        }
        .task {
            guard session.pendingSharedDraft == nil else { return }
            session.pendingSharedDraft = try? SharedMediaImport.consume()
        }
        .environment(router)
        .environment(badges)
        .id(session.userId)
        .task(id: session.accountId) {
            guard session.accountId != nil, let code = session.pendingFounderInvite else { return }
            router.invite = IdentifiableString(value: code)
        }
        .task { await badges.start(userId: session.accountId) }
        .task(id: session.accountId) {
            guard session.accountId != nil else { return }
            while !Task.isCancelled {
                await badges.refreshLives()
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .task(id: session.accountId) {
            // Rôle serveur pour afficher « Centre OWNER » sur iPad uniquement si OWNER.
            if roles.loadedFor != session.accountId {
                await roles.refresh(accountId: session.accountId)
            }
        }
        .task(id: session.accountId) {
            guard let uid = session.accountId else { return }
            await calls.start(userId: uid)
            PushCenter.shared.activate(voip: calls.useCallKit)
        }
        .onChange(of: calls.isPresented, initial: true) { _, shown in
            CallWindow.update(presented: shown, calls: calls)
        }
        .task(id: session.accountId) {
            if session.accountId != nil { PresenceCenter.shared.goOnline() }
        }
        .task(id: session.accountId) {
            // Mini Nova : état par compte, premier accompagnement dès la
            // première connexion (jamais vu par défaut), puis nouveautés 1.0.4.
            MiniNovaCoach.shared.bind(userId: session.accountId ?? session.userId)
            guard session.accountId != nil else { return }
            if let p = (try? await API.privateProfile()).flatMap({ $0 }) {
                MiniNovaCoach.shared.setBirthDateString(p.birthDate)
            }
            MiniNovaCoach.shared.request(.welcome)
            MiniNovaCoach.shared.request(.whatsNew)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            PresenceCenter.shared.goOffline()
        }
        .onChange(of: session.pendingLink, initial: true) { _, url in
            guard let url else { return }
            session.pendingLink = nil
            openLink(url)
        }
        .sheet(item: $router.invite) { code in
            InvitationSheet(code: code.value)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if session.accountId != nil { PresenceCenter.shared.goOnline() }
            Task {
                if session.pendingSharedDraft == nil,
                   let imported = try? SharedMediaImport.consume() {
                    session.pendingSharedDraft = imported
                }
                await calls.checkIncoming()
                await GameInviteCenter.shared.checkPending()
                await RoomInviteCenter.shared.checkPending()
            }
        }
        // Tap sur notification push : consommation UNIQUE. MainTabView n'existe que session prête,
        // donc un tap reçu app fermée/en arrière-plan (pendingDeepLink déjà posé) est consommé au
        // montage via initial:true ; à chaque tap, l'id
        // unique relance cette action, même pour la même conversation. La destination est vidée
        // AVANT toute navigation : jamais rejouée.
        .onChange(of: push.pendingDeepLink?.id, initial: true) { _, _ in
            guard let link = push.pendingDeepLink else { return }
            push.pendingDeepLink = nil
            // Passage par l'état du Router (destination en attente), vidé avant consommation.
            router.pendingDeepLink = link
            guard let staged = router.pendingDeepLink else { return }
            router.pendingDeepLink = nil
            consumeDeepLink(staged)
        }
        .onDisappear {
            CallWindow.update(presented: false, calls: calls)
            PresenceCenter.shared.goOffline()
        }
    }

    /// Consomme la destination d'un tap push, résolue STRICTEMENT par le `type` serveur
    /// (repli par id présent seulement pour les payloads anciens sans type). Vérifie
    /// d'abord : compte destinataire = compte courant, puis existence/accessibilité du
    /// contenu (RLS) — sinon écran « Ce contenu n'est plus disponible » (.unavailable),
    /// jamais un repli vers un autre contenu. Marque la notification lue sans toucher
    /// aux autres compteurs ni aux préférences.
    private func consumeDeepLink(_ link: PendingDeepLink) {
        if let recipient = link.recipientId, recipient != session.accountId, recipient != session.userId {
            print("[NovaMeet] push ignoré : destinataire différent du compte courant")
            return
        }
        Task {
            // Notification lue : par id si le serveur l'a fourni, sinon par type + contenu visé.
            if let nid = link.notificationId {
                _ = try? await API.markNotificationRead(id: nid)
            } else {
                let (kind, post, conv, chan, match, room, live, founderInvitation) = Self.notifKeys(for: link)
                _ = try? await API.markNotificationsRead(kind: kind, postId: post, conversationId: conv,
                    channelId: chan, matchId: match, roomId: room, liveId: live, founderInvitationId: founderInvitation)
            }
            if let uid = session.accountId { await badges.refresh(userId: uid) }
            await openDeepLink(link)
        }
    }

    private static func notifKeys(for link: PendingDeepLink) -> (String, UUID?, UUID?, UUID?, UUID?, UUID?, UUID?, UUID?) {
        switch link.kind {
        case "match": return ("invite", nil, nil, nil, link.matchId, nil, nil, nil)
        case "room": return ("invite", nil, nil, nil, nil, link.roomId, nil, nil)
        case "live", "live_cohost", "live_invite": return (link.kind ?? "live", nil, nil, nil, nil, nil, link.liveId, nil)
        case "call": return ("call", nil, link.conversationId, nil, nil, nil, nil, nil)
        case "founder_invitation", "founder_accepted", "founder_refused":
            return (link.kind ?? "founder_invitation", nil, nil, nil, nil, nil, nil, link.founderInvitationId)
        default:
            if link.matchId != nil { return ("invite", nil, nil, nil, link.matchId, nil, nil, nil) }
            if link.roomId != nil { return ("invite", nil, nil, nil, nil, link.roomId, nil, nil) }
            return ("message", link.postId, link.conversationId, link.channelId, nil, nil, link.liveId, nil)
        }
    }

    private func openDeepLink(_ link: PendingDeepLink) async {
        switch link.kind {
        case "match":
            guard let id = link.matchId, (try? await API.gameMatch(id)) != nil else { return showUnavailable() }
            router.openGame(.onlineMatch(id))
        case "room":
            guard let id = link.roomId, await Self.exists(table: "game_rooms", id: id) else { return showUnavailable() }
            RoomInviteCenter.shared.clear()
            router.openGame(.room(id))
        case "live_invite":
            // Le push amène aux commandes d'acceptation/refus, sans rejoindre automatiquement.
            router.tab = .live
            router.popToRoot(.live)
        case "live", "live_cohost":
            guard let id = link.liveId, await Self.exists(table: "lives", id: id) else { return showUnavailable() }
            router.tab = .home
            router.popToRoot(.home)
            router.home.append(.liveRoom(id))
        case "call":
            await openChatLink(link)
        case "founder_invitation":
            router.tab = .home
            router.popToRoot(.home)
            router.home.append(.myFounderInvitations)
        case "founder_accepted", "founder_refused":
            router.tab = .home
            router.popToRoot(.home)
            router.home.append(.ownerFounderInvitations)
        case "message":
            await openChatLink(link)
        default:
            // Payload ancien sans `type` : un seul id présent tranche (ordre inchangé match > room > conversation).
            if let id = link.matchId {
                guard (try? await API.gameMatch(id)) != nil else { return showUnavailable() }
                router.openGame(.onlineMatch(id))
            } else if let id = link.roomId {
                guard await Self.exists(table: "game_rooms", id: id) else { return showUnavailable() }
                RoomInviteCenter.shared.clear()
                router.openGame(.room(id))
            } else if link.conversationId != nil {
                await openChatLink(link)
            } else if let id = link.liveId {
                guard await Self.exists(table: "lives", id: id) else { return showUnavailable() }
                router.tab = .home
                router.popToRoot(.home)
                router.home.append(.liveRoom(id))
            } else if let id = link.postId {
                router.tab = .home
                router.popToRoot(.home)
                router.home.append(.sharedPost(id))
            } else if let id = link.channelId {
                router.tab = .home
                router.popToRoot(.home)
                router.home.append(.channel(id))
            } else {
                showUnavailable()
            }
        }
    }

    /// Conversation exacte (privée ou de groupe : les deux passent par .chat) ; si elle
    /// n'est plus accessible depuis ce compte, .unavailable plutôt qu'un écran vide.
    private func openChatLink(_ link: PendingDeepLink) async {
        guard let conv = link.conversationId else { return showUnavailable() }
        let accessible = (try? await API.conversations())?.contains { $0.id == conv } ?? false
        guard accessible else { return showUnavailable() }
        let other: Profile? = if let s = link.senderId { try? await API.profile(s) } else { nil }
        router.tab = .messages
        router.popToRoot(.messages)
        router.messages.append(Route.chat(conv, other))
    }

    private func showUnavailable() {
        router.tab = .home
        router.popToRoot(.home)
        router.home.append(.unavailable)
    }

    private static func exists(table: String, id: UUID) async -> Bool {
        let rows: [IDRow] = (try? await Supa.client.from(table).select("id")
            .eq("id", value: id.uuidString).limit(1).execute().value) ?? []
        return !rows.isEmpty
    }

    /// NovaMeet post links (Universal Links or the app's own scheme) open the post in the app.
    private func openLink(_ url: URL) {
        // Le parrainage /r/ est capturé à la racine avant l'authentification.
        // Ce garde-fou ne navigue jamais vers une publication ou une invitation fondateur.
        if let referral = NovaLinks.referralCode(from: url) {
            if session.accountId == nil { session.stageReferral(referral) }
            else { session.authNotice = "Le parrainage ne peut être attribué qu’à un nouveau compte." }
            return
        }
        if let code = NovaLinks.inviteCode(from: url) {
            session.stageFounderInvite(code)
            router.invite = IdentifiableString(value: code)
            return
        }
        guard let id = NovaLinks.postId(from: url) else { return }
        router.tab = .home
        router.popToRoot(.home)
        router.home.append(.sharedPost(id))
    }
}

/// Glass capsule tab bar: Accueil, Vidéos, Créer (glowing centre), Messages, Profil.
struct NovaTabBar: View {
    @Environment(Router.self) private var router
    @Environment(BadgeCenter.self) private var badges

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            item(.home, title: "Accueil", icon: "house", filled: "house.fill")
            item(.videos, title: "Vidéos", icon: "play", filled: "play.fill")
            item(.live, title: "LIVE", icon: "dot.radiowaves.left.and.right", filled: "dot.radiowaves.left.and.right", badge: badges.activeLivesCount)
            createButton
            item(.messages, title: "Messages", icon: "bubble.left", filled: "bubble.left.fill", badge: badges.unreadMessages)
            item(.profile, title: "Profil", icon: "person", filled: "person.fill")
        }
        .padding(.horizontal, 6)
        .frame(height: 70)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Nova.bg.opacity(0.4), in: Capsule())
        .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.2), Nova.violet.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private func item(_ tab: AppTab, title: String, icon: String, filled: String, badge: Int = 0) -> some View {
        let selected = router.tab == tab
        return Button {
            Haptics.soft()
            if router.tab == tab { router.popToRoot(tab) }
            router.tab = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: selected ? filled : icon)
                    .font(.system(size: 21, weight: .medium))
                    .symbolEffect(.bounce, value: selected)
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text(badge > 9 ? "9+" : "\(badge)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(Nova.pink, in: Capsule())
                                .offset(x: 10, y: -6)
                        }
                    }
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(selected ? AnyShapeStyle(LinearGradient(colors: [Nova.violet, Color(red: 0.8, green: 0.4, blue: 1)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.white.opacity(0.75)))
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var createButton: some View {
        Button {
            Haptics.tap()
            router.showCreate = true
        } label: {
            VStack(spacing: 2) {
                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 66, height: 44)
                    .background(Nova.gradient, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                    .shadow(color: Nova.cyan.opacity(0.6), radius: 10, x: -4)
                    .shadow(color: Nova.violet.opacity(0.6), radius: 10, x: 4)
                Text("Créer").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Créer une publication")
    }
}

enum LiveBadgePolicy {
    static func count(in lives: [LiveRow]) -> Int {
        lives.filter(\.isLive).count
    }
}

/// Live unread counters (messages + notifications) driven by Supabase realtime.
@Observable
final class BadgeCenter {
    var unreadNotifications = 0
    var unreadMessages = 0
    /// Demandes d'amis en attente (abonnés non suivis en retour), pour la bulle Amis.
    var pendingFriendRequests = 0
    var activeLivesCount = 0
    private var started = false

    func start(userId: UUID?) async {
        guard !started, let userId else { return }
        started = true
        await refresh(userId: userId)
        await refreshLives()
        let channel = Supa.base.channel("badges-\(userId.uuidString.lowercased())")
        let notes = channel.postgresChange(InsertAction.self, schema: "public", table: "notifications", filter: "user_id=eq.\(userId.uuidString.lowercased())")
        let msgs = channel.postgresChange(InsertAction.self, schema: "public", table: "messages")
        let invites = channel.postgresChange(InsertAction.self, schema: "public", table: "game_matches", filter: "guest_id=eq.\(userId.uuidString.lowercased())")
        let roomInvites = channel.postgresChange(InsertAction.self, schema: "public", table: "game_room_players", filter: "user_id=eq.\(userId.uuidString.lowercased())")
        do {
            try await channel.subscribeWithError()
        } catch {
            print("[NovaMeet] badge realtime failed: \(error)")
            return
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await note in notes {
                    let kind = note.record["kind"]?.stringValue ?? ""
                    await MainActor.run {
                        if ["like", "comment", "follow", "mention"].contains(kind) { SoundCenter.shared.play(.social) }
                    }
                    await self.refresh(userId: userId)
                }
            }
            group.addTask {
                for await msg in msgs {
                    let sender = msg.record["sender_id"]?.stringValue.flatMap(UUID.init(uuidString:))
                    let conv = msg.record["conversation_id"]?.stringValue.flatMap(UUID.init(uuidString:))
                    await MainActor.run {
                        if let sender, sender != userId, conv != SoundCenter.shared.openConversation {
                            SoundCenter.shared.play(.message)
                        }
                    }
                    await self.refresh(userId: userId)
                }
            }
            group.addTask {
                for await row in invites {
                    guard let raw = row.record["id"]?.stringValue, let id = UUID(uuidString: raw),
                          let match = try? await API.gameMatch(id) else { continue }
                    await GameInviteCenter.shared.receive(match)
                }
            }
            group.addTask {
                for await row in roomInvites {
                    guard row.record["status"]?.stringValue == "invited",
                          let raw = row.record["room_id"]?.stringValue, let id = UUID(uuidString: raw) else { continue }
                    await RoomInviteCenter.shared.receive(id)
                }
            }
        }
    }

    func refreshLives() async {
        guard let lives = try? await API.runningLives() else { return }
        activeLivesCount = LiveBadgePolicy.count(in: lives)
    }

    func refresh(userId: UUID) async {
        if let n = try? await API.unreadNotificationCount() { unreadNotifications = n }
        if let ids = try? await API.pendingFollowBackIds() { pendingFriendRequests = ids.count }
        if let convs = try? await API.conversations() {
            unreadMessages = convs.filter { conv in
                guard let mine = conv.conversationMembers.first(where: { $0.userId == userId }) else { return false }
                return conv.lastMessageAt > mine.lastReadAt.addingTimeInterval(1) && !conv.lastMessagePreview.isEmpty
            }.count
        }
    }
}
