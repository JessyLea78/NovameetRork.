import SwiftUI

enum AppTab: Hashable {
    case home, videos, messages, profile
    /// Sections grand écran uniquement (barre latérale iPad) : jamais affichées sur iPhone compact,
    /// où les seuls onglets restent les quatre ci-dessus.
    case live, games, premium, rewards, owner, settings
}

enum Route: Hashable {
    case profile(UUID)
    case chat(UUID, Profile?)
    case hashtag(String)
    case notifications
    case friends
    case search
    case novaWorld
    case passport
    case country(String)
    case settings
    case editProfile
    case changePassword
    case blocked
    case notificationPrefs
    case legal(LegalDoc)
    case newMessage
    case post(Post)
    case sharedPost(UUID)
    case storyComments(UUID)
    case games
    case gameDetail(GameKind)
    case playGame(GameLaunch)
    case onlineMatch(UUID)
    case room(UUID)
    case security
    case ownerAdmin
    case founderSpace
    case myFounderInvitations
    case ownerFounderInvitations
    case rewards
    case referral
    case live
    case liveRoom(UUID)
    case certification
    case profileStats(UUID)
    case miniNovaTips
    /// Chaîne ouverte depuis une notification (la chaîne est chargée puis son détail affiché).
    case channel(UUID)
    /// Destination d'une notification dont le contenu a disparu ou est inaccessible :
    /// jamais un écran vide ni un repli générique vers un autre contenu.
    case unavailable

    /// A screen that shows a running game. Opening a new game replaces it instead of stacking.
    var isGameScreen: Bool {
        switch self {
        case .playGame, .onlineMatch, .room: true
        default: false
        }
    }
}

/// Destination complète d'un tap sur notification push, telle que reçue dans le payload APNs.
/// `id` est unique par tap : ré-toucher la même conversation produit un nouvel id, donc
/// l'onChange de consommation se déclenche à chaque fois (l'ancien pendingChat, comparé
/// par conversation, ratait le second tap sur la même conversation).
/// `kind` est le `type` du payload serveur (« message », « match », « room », « call ») ;
/// il est absent des payloads anciens, où la déduction par id présent sert de repli.
nonisolated struct PendingDeepLink: Hashable, Sendable {
    let id: UUID
    let kind: String?
    let conversationId: UUID?
    let senderId: UUID?
    let postId: UUID?
    let channelId: UUID?
    let matchId: UUID?
    let roomId: UUID?
    let liveId: UUID?
    let founderInvitationId: UUID?
    let actorId: UUID?
    let notificationId: UUID?
    /// Compte destinataire annoncé par le serveur ; ignoré si différent du compte courant.
    let recipientId: UUID?
}

struct IdentifiableString: Identifiable, Hashable {
    let value: String
    var id: String { value }
}

enum LegalDoc: String, Hashable {
    case privacy, terms
}

/// One navigation path per tab. The custom tab bar is shown only while the active tab is at its root,
/// so every pushed detail screen owns the bottom edge alone.
@Observable
final class Router {
    var tab: AppTab = .home
    var home: [Route] = []
    var videos: [Route] = []
    var messages: [Route] = []
    var profile: [Route] = []
    var live: [Route] = []
    var games: [Route] = []
    var premium: [Route] = []
    var rewards: [Route] = []
    var owner: [Route] = []
    var settings: [Route] = []
    var showCreate = false
    /// Media imported from the system share sheet, passed into the standard composer.
    var pendingImportedDraft: ComposeDraft?
    /// Invitation link waiting to be shown (founder token or referral code).
    var invite: IdentifiableString?
    /// Destination d'un tap sur notification push, en attente de consommation.
    /// Consommée UNIQUEMENT par MainTabView quand la session est prête et l'arbre monté
    /// (onChange initial + id unique par tap) ; vidée AVANT la navigation pour ne jamais
    /// être rejouée. Voir PushCenter (producteur) et RootView (consommateur).
    var pendingDeepLink: PendingDeepLink?

    var tabBarVisible: Bool {
        switch tab {
        case .home: home.isEmpty
        case .videos: videos.isEmpty
        case .messages: messages.isEmpty
        case .profile: profile.isEmpty
        case .live: live.isEmpty
        case .games: games.isEmpty
        case .premium: premium.isEmpty
        case .rewards: rewards.isEmpty
        case .owner: owner.isEmpty
        case .settings: settings.isEmpty
        }
    }

    private var current: [Route] {
        get {
            switch tab {
            case .home: home
            case .videos: videos
            case .messages: messages
            case .profile: profile
            case .live: live
            case .games: games
            case .premium: premium
            case .rewards: rewards
            case .owner: owner
            case .settings: settings
            }
        }
        set {
            switch tab {
            case .home: home = newValue
            case .videos: videos = newValue
            case .messages: messages = newValue
            case .profile: profile = newValue
            case .live: live = newValue
            case .games: games = newValue
            case .premium: premium = newValue
            case .rewards: rewards = newValue
            case .owner: owner = newValue
            case .settings: settings = newValue
            }
        }
    }

    func push(_ route: Route) {
        current.append(route)
    }

    /// Opens a game screen. When a game screen is already on top (replay, rematch, accepted invite
    /// from a game), it is replaced so games never pile up in the back stack.
    func openGame(_ route: Route) {
        var path = current
        while let last = path.last, last.isGameScreen { path.removeLast() }
        if path.last == route { current = path; return }
        path.append(route)
        current = path
    }

    /// Goes straight back to the NovaGames hub, dropping every game screen above it.
    func backToGames() {
        var path = current
        if let idx = path.lastIndex(of: .games) {
            path = Array(path.prefix(through: idx))
        } else {
            while let last = path.last, last.isGameScreen || { if case .gameDetail = last { return true }; return false }() {
                path.removeLast()
            }
            path.append(.games)
        }
        current = path
    }

    func popToRoot(_ tab: AppTab) {
        switch tab {
        case .home: home = []
        case .videos: videos = []
        case .messages: messages = []
        case .profile: profile = []
        case .live: live = []
        case .games: games = []
        case .premium: premium = []
        case .rewards: rewards = []
        case .owner: owner = []
        case .settings: settings = []
        }
    }
}

extension View {
    /// Registers every pushed screen on a tab's NavigationStack.
    func novaDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            Group {
                switch route {
                case .profile(let id): UserProfileView(userId: id)
                case .chat(let id, let other): ChatView(conversationId: id, other: other)
                case .hashtag(let tag): HashtagView(tag: tag)
                case .notifications: NotificationsView()
                case .friends: FriendsView()
                case .search: SearchView()
                case .novaWorld: NovaWorldView()
                case .passport: PassportView()
                case .country(let code): CountryView(code: code)
                case .settings: SettingsView()
                case .editProfile: EditProfileView()
                case .changePassword: ChangePasswordView()
                case .blocked: BlockedAccountsView()
                case .notificationPrefs: NotificationPrefsView()
                case .legal(let doc): LegalView(doc: doc)
                case .newMessage: NewMessageView()
                case .post(let post): PostDetailView(post: post)
                case .sharedPost(let id): SharedPostView(postId: id)
                case .storyComments(let id): StoryCommentsSheet(storyId: id)
                case .games: GamesHubView()
                case .gameDetail(let kind): GameDetailView(kind: kind)
                case .playGame(let launch): GamePlayView(launch: launch)
                case .onlineMatch(let id): OnlineMatchView(matchId: id)
                case .room(let id): RoomView(roomId: id)
                case .security: SecurityView()
                case .ownerAdmin: OwnerGuard { OwnerAdminView() }
                case .founderSpace: OwnerGuard(gateOwnerOnly: true) { FounderSpaceView() }
                case .myFounderInvitations: MyFounderInvitationsView()
                case .ownerFounderInvitations: OwnerGuard { AdminInvitationsView() }
                case .rewards: NovaRewardsView()
                case .referral: ReferralView()
                case .live: LiveHubView()
                case .liveRoom(let id): LiveRoomView(liveId: id)
                case .certification: CertificationView()
                case .profileStats(let id): ProfileStatsView(profileId: id)
                case .miniNovaTips: MiniNovaTipsView()
                case .channel(let id): ChannelNotificationDestination(channelId: id)
                case .unavailable:
                    EmptyState(icon: "eye.slash", title: "Contenu indisponible",
                               message: "Ce contenu n'est plus disponible : il a été supprimé ou n'est plus accessible depuis votre compte.")
                        .padding(24)
                }
            }
            .toolbar(.hidden, for: .tabBar)
        }
    }

    func novaNavBar() -> some View {
        self
            .toolbarBackground(Nova.bg.opacity(0.85), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
