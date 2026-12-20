import Foundation
import Observation
import SwiftUI

/// Contextes d'apparition des conseils Mini Nova (moteur local, gratuit, sans IA ni réseau).
enum MiniNovaContext: String, CaseIterable, Sendable {
    case welcome, home, firstPost, firstStory, camera, messages, calls, live, games, novaWorld, invites, whatsNew
}

/// Un conseil Mini Nova : texte court + destination réelle via `Router`.
nonisolated struct MiniNovaCoachTip: Identifiable, Hashable, Sendable {
    let id: String
    let context: MiniNovaContext
    let title: String
    let body: String
    let expression: MiniNovaExpression
    let tab: AppTab?
    let route: Route?
    let opensCreate: Bool

    nonisolated init(id: String, context: MiniNovaContext, title: String, body: String,
                     expression: MiniNovaExpression = .happy, tab: AppTab? = nil,
                     route: Route? = nil, opensCreate: Bool = false) {
        self.id = id; self.context = context; self.title = title; self.body = body
        self.expression = expression; self.tab = tab; self.route = route; self.opensCreate = opensCreate
    }
}

extension MiniNovaCoachTip {
    static let catalog: [MiniNovaCoachTip] = [
        MiniNovaCoachTip(id: "welcome", context: .welcome, title: "Bienvenue sur NovaMeet",
                         body: "Je suis Mini Nova, votre guide. Je vous montrerai les bons réflexes, un conseil à la fois, sans jamais vous interrompre pendant un appel ou un LIVE.",
                         expression: .party, tab: .home),
        MiniNovaCoachTip(id: "home", context: .home, title: "Bienvenue à l'accueil",
                         body: "Ici commence votre fil : les stories en haut, les publications ci-dessous. Le bouton Créer, au centre de la barre, lance votre premier contenu."),
        MiniNovaCoachTip(id: "first_post", context: .firstPost, title: "Votre première publication",
                         body: "Appuyez sur Créer, choisissez une photo, une vidéo ou un texte, ajoutez une légende, puis publiez : c'est prêt en quelques secondes.",
                         opensCreate: true),
        MiniNovaCoachTip(id: "first_story", context: .firstStory, title: "Votre première story",
                         body: "Depuis le menu Créer, choisissez « Créer une story » : photo ou vidéo de 60 secondes maximum, avec filtres, musique et autocollants.",
                         opensCreate: true),
        MiniNovaCoachTip(id: "camera_filters", context: .camera, title: "Caméra et filtres",
                         body: "Pendant une capture, parcourez les filtres Beauté, Amusant, Artistique et Effets, puis réglez leur intensité avant d'envoyer.",
                         opensCreate: true),
        MiniNovaCoachTip(id: "messages", context: .messages, title: "Vos messages",
                         body: "Retrouvez vos conversations ici. Le bouton en haut à droite permet de démarrer une nouvelle discussion ou un groupe.",
                         tab: .messages),
        MiniNovaCoachTip(id: "calls", context: .calls, title: "Les appels NovaMeet",
                         body: "Depuis une conversation, touchez l'icône d'appel vocal ou vidéo en haut de l'écran pour appeler votre contact.",
                         tab: .messages),
        MiniNovaCoachTip(id: "live", context: .live, title: "Lancez votre premier LIVE",
                         body: "Le LIVE est réservé aux membres de 18 ans et plus. Quand vous êtes prêt, le bouton « Lancer un LIVE » se trouve dans le menu Créer.",
                         expression: .party, route: .live),
        MiniNovaCoachTip(id: "games", context: .games, title: "Bienvenue dans NovaGames",
                         body: "Des jeux gratuits, seul, à plusieurs ou en ligne avec vos amis. Touchez un jeu pour voir ses règles avant de jouer.",
                         expression: .party, route: .games),
        MiniNovaCoachTip(id: "nova_world", context: .novaWorld, title: "Découvrez NovaWorld",
                         body: "Un nouvel univers NovaMeet arrive. Cette première page vous en montre déjà la planète et les idées à venir.",
                         expression: .thinking, route: .novaWorld),
        MiniNovaCoachTip(id: "invites", context: .invites, title: "Invitez vos amis",
                         body: "Partagez votre lien personnel ou votre code QR : quand un ami s'inscrit avec, il apparaît dans vos invitations.",
                         route: .referral),
        MiniNovaCoachTip(id: "whatsnew_1_0_4", context: .whatsNew, title: "Nouveautés de la 1.0.4",
                         body: "La version 1.0.4 arrive avec son lot d'améliorations. Je reste à vos côtés pour vous les faire découvrir au bon moment.",
                         expression: .party, tab: .home),
    ]

    static func tip(for context: MiniNovaContext) -> MiniNovaCoachTip? {
        catalog.first { $0.context == context }
    }
}

/// Moteur de conseils local Mini Nova. État persistant par utilisateur
/// (`UserDefaults`, jamais vu par défaut : les comptes existants reçoivent
/// l'accompagnement), un seul conseil visible à la fois, délai minimal de
/// 90 s entre deux conseils, jamais pendant un appel ou un LIVE.
@Observable
@MainActor
final class MiniNovaCoach {
    static let shared = MiniNovaCoach()

    static let enabledKey = "novameet.miniNova.enabled"
    static let minimumInterval: TimeInterval = 90

    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
    }
    var currentTip: MiniNovaCoachTip?
    /// Vrai pendant qu'un LIVE est à l'écran (posé par l'hôte).
    var externallySuppressed = false

    private(set) var userId: UUID?
    private var birthDate: Date?
    private var queue: [MiniNovaCoachTip] = []
    private var shownThisSession: Set<String> = []
    private var lastShownAt: Date?

    private init() {
        let d = UserDefaults.standard
        enabled = d.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    // MARK: - Liaison utilisateur

    /// À appeler dès que la session est connue (et à chaque changement de compte).
    func bind(userId: UUID?) {
        guard userId != self.userId else { return }
        self.userId = userId
        currentTip = nil
        shownThisSession = []
        lastShownAt = loadLastShownAt()
        if userId != nil { pump() }
    }

    /// Date de naissance déjà chargée côté app, si disponible (sinon le
    /// conseil LIVE n'est pas bloqué : seul un moins de 18 ans connu le masque).
    func setBirthDateString(_ value: String?) {
        guard let value, !value.isEmpty else { return }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        if let date = df.date(from: value) { birthDate = date }
    }

    var isEligibleForLive: Bool {
        guard let birthDate else { return true }
        return Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year ?? 0 >= 18
    }

    // MARK: - Persistance par utilisateur

    private var prefix: String {
        "novameet.miniNovaCoach.v1.\(userId?.uuidString.lowercased() ?? "anonymous")"
    }

    private func seenSet() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: prefix + ".seen") ?? [])
    }

    private func saveSeen(_ values: Set<String>) {
        UserDefaults.standard.set(Array(values), forKey: prefix + ".seen")
    }

    private func hiddenSet() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: prefix + ".hidden") ?? [])
    }

    private func snoozedUntil(_ id: String) -> Date? {
        let dict = UserDefaults.standard.dictionary(forKey: prefix + ".snoozedUntil") as? [String: TimeInterval] ?? [:]
        guard let t = dict[id] else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private func loadLastShownAt() -> Date? {
        let t = UserDefaults.standard.double(forKey: prefix + ".lastShownAt")
        guard t > 0 else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    /// Conseils déjà vus pour l'utilisateur courant (badges de l'écran Conseils).
    var shownIds: Set<String> { seenSet() }

    // MARK: - Demandes

    func request(_ context: MiniNovaContext) {
        guard let tip = MiniNovaCoachTip.tip(for: context) else { return }
        request(tip)
    }

    func request(_ tip: MiniNovaCoachTip) {
        guard enabled else { return }
        guard currentTip?.id != tip.id, !queue.contains(where: { $0.id == tip.id }) else { return }
        queue.append(tip)
        pump()
    }

    /// Retente le conseil en file (audience, délai, fin de suppression).
    func retryPending() { pump() }

    private func isDisplayable(_ tip: MiniNovaCoachTip) -> Bool {
        guard isEligible(tip) else { return false }
        guard !seenSet().contains(tip.id), !hiddenSet().contains(tip.id) else { return false }
        if let until = snoozedUntil(tip.id), Date() < until { return false }
        guard !shownThisSession.contains(tip.context.rawValue) else { return false }
        return true
    }

    private func isEligible(_ tip: MiniNovaCoachTip) -> Bool {
        if tip.context == .live { return isEligibleForLive }
        return true
    }

    private func pump() {
        guard enabled, userId != nil, currentTip == nil else { return }
        guard !externallySuppressed, !CallManager.shared.isPresented else { return }
        queue.removeAll { !isDisplayable($0) }
        guard let tip = queue.first else { return }
        if let last = lastShownAt, Date().timeIntervalSince(last) < Self.minimumInterval { return }
        queue.removeFirst()
        show(tip)
    }

    private func show(_ tip: MiniNovaCoachTip) {
        currentTip = tip
        shownThisSession.insert(tip.context.rawValue)
        lastShownAt = Date()
        UserDefaults.standard.set(lastShownAt!.timeIntervalSince1970, forKey: prefix + ".lastShownAt")
        var seen = seenSet()
        seen.insert(tip.id)
        saveSeen(seen)
    }

    // MARK: - Actions de la carte

    /// « Me montrer » : conseil marqué vu, l'hôte navigue réellement.
    func acknowledge() {
        currentTip = nil
        pump()
    }

    /// « Plus tard » : le même conseil reviendra après 24 h (une fois reporté,
    /// il peut encore être revu ; au-delà du report, il ne se représente plus
    /// tant qu'il est marqué vu).
    func snooze() {
        guard let tip = currentTip, userId != nil else { currentTip = nil; return }
        currentTip = nil
        var seen = seenSet()
        seen.remove(tip.id)
        saveSeen(seen)
        var dict = UserDefaults.standard.dictionary(forKey: prefix + ".snoozedUntil") as? [String: TimeInterval] ?? [:]
        dict[tip.id] = Date().addingTimeInterval(24 * 3600).timeIntervalSince1970
        UserDefaults.standard.set(dict, forKey: prefix + ".snoozedUntil")
        // Le contexte redevient disponible à une prochaine session (après 24 h).
        shownThisSession.remove(tip.context.rawValue)
    }

    /// « Ne plus afficher » : ce conseil ne revient jamais pour cet utilisateur.
    func dismissForever() {
        guard let tip = currentTip, userId != nil else { currentTip = nil; return }
        currentTip = nil
        var seen = seenSet(); seen.insert(tip.id); saveSeen(seen)
        var hidden = hiddenSet(); hidden.insert(tip.id)
        UserDefaults.standard.set(Array(hidden), forKey: prefix + ".hidden")
    }

    /// Relecture manuelle depuis l'écran « Conseils » (ignore l'état vu/reporté).
    func preview(_ tip: MiniNovaCoachTip) {
        guard enabled else { return }
        queue.removeAll { $0.id == tip.id }
        currentTip = tip
    }

    /// « Revoir les conseils » : tout l'état Mini Nova de l'utilisateur repart à zéro.
    func resetAll() {
        currentTip = nil
        queue = []
        shownThisSession = []
        lastShownAt = nil
        let d = UserDefaults.standard
        for key in [prefix + ".seen", prefix + ".hidden", prefix + ".snoozedUntil", prefix + ".lastShownAt",
                    "novameet.miniNova.shown", "novameet.miniNova.snoozed", "novameet.miniNova.snoozeCount", "novameet.miniNova.lastShownAt"] {
            d.removeObject(forKey: key)
        }
    }
}

// MARK: - Compatibilité anciens déclencheurs

/// Anciens déclencheurs encore utilisés par des écrans hors périmètre
/// (GamesHubView, NovaWorldView) : ils alimentent le même moteur.
enum MiniNovaTrigger {
    case firstPost, firstInvite, qrCode, firstFilter, games, novaWorld
    case newFeature(String)
}

@MainActor
enum MiniNova {
    static func trigger(_ trigger: MiniNovaTrigger) {
        let coach = MiniNovaCoach.shared
        switch trigger {
        case .firstPost: coach.request(.firstPost)
        case .firstInvite, .qrCode: coach.request(.invites)
        case .firstFilter: coach.request(.camera)
        case .games: coach.request(.games)
        case .novaWorld: coach.request(.novaWorld)
        case .newFeature(let key):
            if key.contains("1.0.4") { coach.request(.whatsNew) }
        }
    }
}

// MARK: - Présentation (bulle non bloquante en bas)

private struct MiniNovaHostModifier: ViewModifier {
    @Environment(Router.self) private var router: Router?
    @State private var coach = MiniNovaCoach.shared

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let tip = coach.currentTip, coach.enabled {
                    tipCard(tip)
                        .padding(.horizontal, 16)
                        .padding(.bottom, (router?.tabBarVisible ?? false) ? 92 : 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: coach.currentTip?.id)
            .onChange(of: suppressionState, initial: true) { _, suppressed in
                coach.externallySuppressed = suppressed
                if !suppressed { coach.retryPending() }
            }
            .onChange(of: coach.enabled) { _, on in
                if !on {
                    coach.currentTip = nil
                }
            }
            .task {
                while true {
                    try? await Task.sleep(for: .seconds(15))
                    if !coach.externallySuppressed { coach.retryPending() }
                }
            }
    }

    /// Vrai pendant qu'un LIVE est à l'écran ; les appels sont vérifiés dans le moteur.
    private var suppressionState: Bool {
        guard let router else { return false }
        let routes = router.home + router.videos + router.messages + router.profile + router.live
        return routes.contains { route in
            switch route { case .live, .liveRoom: true; default: false }
        }
    }

    @ViewBuilder
    private func tipCard(_ tip: MiniNovaCoachTip) -> some View {
        HStack(alignment: .top, spacing: 12) {
            MiniNovaMascot(size: 52, expression: tip.expression)
                .frame(width: 62, height: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(tip.title).font(.headline).foregroundStyle(.white)
                Text(tip.body).font(.subheadline).foregroundStyle(Nova.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Me montrer") { showMe(tip) }
                        .font(.caption.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Nova.gradient, in: Capsule())
                    Button("Plus tard") { Haptics.tap(); coach.snooze(); coach.retryPending() }
                        .font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    Button("Ne plus afficher") { Haptics.tap(); coach.dismissForever(); coach.retryPending() }
                        .font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary)
                        .padding(.vertical, 7)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .glass(22, glow: true)
        .accessibilityElement(children: .contain)
    }

    /// « Me montrer » guide réellement : onglet/écran concerné, ou menu Créer.
    private func showMe(_ tip: MiniNovaCoachTip) {
        Haptics.tap()
        coach.acknowledge()
        guard let router else { return }
        if tip.opensCreate {
            router.showCreate = true
        } else if let tab = tip.tab {
            router.tab = tab
            router.popToRoot(tab)
        } else if let route = tip.route {
            switch route {
            case .referral:
                router.tab = .profile
                router.popToRoot(.profile)
                router.push(.referral)
            default:
                router.tab = .home
                router.popToRoot(.home)
                router.push(route)
            }
        }
    }
}

extension View {
    /// Pose une fois, sur la racine de l'app (MainTabView). Affiche les
    /// conseils Mini Nova au-dessus de la barre d'onglets, jamais en plein
    /// écran, et les supprime pendant les LIVE.
    func miniNovaHost() -> some View { modifier(MiniNovaHostModifier()) }

    /// Déclencheur réel d'un conseil Mini Nova à l'apparition de l'écran.
    func miniNovaTip(_ context: MiniNovaContext) -> some View {
        onAppear { MiniNovaCoach.shared.request(context) }
    }
}
