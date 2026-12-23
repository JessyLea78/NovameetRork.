import SwiftUI
import Supabase

// MARK: - Catalog

enum GameKind: String, CaseIterable, Hashable, Identifiable, Codable {
    case snake, tictactoe, quiz, memory, connect4, ludo, snakesLadders, checkers, g2048, rps, hangman, petitBac, dominoes, crazyEights, novaColor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .snake: "Snake"
        case .tictactoe: "Morpion"
        case .quiz: "Quiz"
        case .memory: "Memory"
        case .connect4: "Puissance 4"
        case .ludo: "Ludo"
        case .snakesLadders: "Serpents & Échelles"
        case .checkers: "Dames"
        case .g2048: "2048"
        case .rps: "Pierre-Feuille-Ciseaux"
        case .hangman: "Pendu"
        case .petitBac: "Petit Bac"
        case .dominoes: "Dominos"
        case .crazyEights: "8 américain"
        case .novaColor: "Nova Color"
        }
    }

    var tagline: String {
        switch self {
        case .snake: "Arène néon en 3D, de plus en plus rapide."
        case .tictactoe: "Trois en ligne, le classique."
        case .quiz: "439 questions, 9 thèmes, 3 niveaux."
        case .memory: "Retrouve toutes les paires."
        case .connect4: "Aligne quatre jetons."
        case .ludo: "Course de pions, jusqu'à 4 joueurs."
        case .snakesLadders: "Grimpe les échelles, évite les serpents."
        case .checkers: "Prises obligatoires, dames volantes."
        case .g2048: "Fusionne les tuiles jusqu'à 2048."
        case .rps: "Premier à 3 manches gagnées."
        case .hangman: "Devine le mot avant d'être pendu."
        case .petitBac: "Une lettre, six catégories, top chrono."
        case .dominoes: "Pose tes tuiles, vide ta main."
        case .crazyEights: "Même couleur ou même valeur, le 8 change tout."
        case .novaColor: "Cartes néon, +2, inversions et jokers."
        }
    }

    var symbol: String {
        switch self {
        case .snake: "scribble.variable"
        case .tictactoe: "number"
        case .quiz: "questionmark.bubble.fill"
        case .memory: "square.grid.3x3.fill"
        case .connect4: "circle.grid.3x3.fill"
        case .ludo: "die.face.5.fill"
        case .snakesLadders: "stairs"
        case .checkers: "checkerboard.rectangle"
        case .g2048: "square.stack.3d.up.fill"
        case .rps: "hand.raised.fingers.spread.fill"
        case .hangman: "character.textbox"
        case .petitBac: "list.bullet.rectangle.portrait.fill"
        case .dominoes: "rectangle.split.2x1.fill"
        case .crazyEights: "suit.club.fill"
        case .novaColor: "rectangle.on.rectangle.angled.fill"
        }
    }

    var colors: [Color] {
        switch self {
        case .snake: [Nova.cyan, Color(red: 0.2, green: 0.95, blue: 0.6)]
        case .tictactoe: [Nova.blue, Nova.cyan]
        case .quiz: [Nova.violet, Nova.pink]
        case .memory: [Nova.pink, Nova.violet]
        case .connect4: [Nova.cyan, Nova.blue]
        case .ludo: [Color(red: 1, green: 0.75, blue: 0.2), Nova.pink]
        case .snakesLadders: [Color(red: 0.2, green: 0.95, blue: 0.6), Nova.blue]
        case .checkers: [Nova.violet, Nova.blue]
        case .g2048: [Color(red: 1, green: 0.75, blue: 0.2), Nova.violet]
        case .rps: [Nova.pink, Nova.cyan]
        case .hangman: [Nova.amber, Nova.pink]
        case .petitBac: [Nova.mint, Nova.cyan]
        case .dominoes: [Nova.amber, Nova.blue]
        case .crazyEights: [Nova.cyan, Nova.pink]
        case .novaColor: [Nova.pink, Nova.amber]
        }
    }

    var gradient: LinearGradient { LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing) }

    var modes: [GameMode] {
        switch self {
        case .snake, .g2048: [.solo, .online, .challenge]
        case .quiz, .memory: [.solo, .local2, .online, .challenge]
        case .tictactoe, .connect4, .rps: [.vsAI, .local2, .online]
        case .ludo, .snakesLadders: [.vsAI, .local2, .online]
        case .checkers: [.vsAI, .local2, .online]
        case .hangman: [.solo, .online]
        case .petitBac: [.vsAI, .online]
        case .dominoes, .crazyEights, .novaColor: [.vsAI, .online]
        }
    }

    var hasDifficulty: Bool {
        switch self {
        case .snakesLadders, .g2048, .quiz, .hangman: false
        default: true
        }
    }

    /// Key of the server leaderboard, for score games.
    var scoreKey: String? {
        switch self {
        case .snake: "snake"
        case .g2048: "2048"
        case .memory: "memory"
        case .quiz: "quiz"
        case .hangman: "hangman"
        default: nil
        }
    }

    /// Games whose rules can be set before playing (shared with every player online).
    var hasSettings: Bool { [.quiz, .hangman, .petitBac, .dominoes, .crazyEights, .novaColor].contains(self) }

    /// Key used by the server for online matches.
    var onlineKey: String? {
        switch self {
        case .tictactoe: "tictactoe"
        case .connect4: "connect4"
        case .rps: "rps"
        default: nil
        }
    }

    static func fromOnline(_ key: String) -> GameKind? {
        allCases.first { $0.onlineKey == key }
    }

    /// Key used by the server for multiplayer rooms (2 to 4 players).
    var roomKey: String? {
        switch self {
        case .ludo: "ludo"
        case .snakesLadders: "snakes_ladders"
        case .checkers: "checkers"
        case .memory: "memory"
        case .quiz: "quiz"
        case .snake: "snake"
        case .g2048: "2048"
        case .hangman: "hangman"
        case .petitBac: "petitbac"
        case .dominoes: "dominoes"
        case .crazyEights: "crazy_eights"
        case .novaColor: "novacolor"
        default: nil
        }
    }

    static func fromRoom(_ key: String) -> GameKind? {
        allCases.first { $0.roomKey == key }
    }

    /// Players in an online room, host included.
    var roomMaxPlayers: Int { self == .checkers ? 2 : 4 }

    /// Players on this phone (people or computer opponents), up to 4 for these games.
    var maxPlayers: Int { [.ludo, .snakesLadders, .dominoes, .petitBac, .crazyEights, .novaColor].contains(self) ? 4 : 2 }
}

enum GameMode: String, Hashable, Codable {
    case solo, vsAI, local2, online, challenge

    var title: String {
        switch self {
        case .solo: "Solo"
        case .vsAI: "Contre l'IA"
        case .local2: "À plusieurs sur ce téléphone"
        case .online: "En ligne avec un ami"
        case .challenge: "Défier un ami"
        }
    }

    var icon: String {
        switch self {
        case .solo: "person.fill"
        case .vsAI: "cpu"
        case .local2: "person.2.fill"
        case .online: "globe"
        case .challenge: "trophy.fill"
        }
    }
}

enum GameDifficulty: String, CaseIterable, Hashable, Codable {
    case easy, medium, hard
    var title: String {
        switch self {
        case .easy: "Facile"
        case .medium: "Moyen"
        case .hard: "Difficile"
        }
    }
}

struct GameLaunch: Hashable {
    var kind: GameKind
    var mode: GameMode
    var difficulty: GameDifficulty = .medium
    var players: Int = 2
    var settings = GameSettings()
}

// MARK: - Settings (solo and online, same values as the server)

nonisolated struct GameSettings: Hashable, Codable, Sendable {
    var quizCategory = "mix"
    var quizCount = 10
    var quizDifficulty = "mix"
    var hangmanCategory = "mix"
    var hangmanDifficulty = "medium"
    var hangmanRounds = 3
    var pbDuration = 90
    var pbRounds = 3
    var pbCategories = PetitBacRules.defaultCategories
    var dominoTarget = 50
    var crazyTarget = 100
    var novaTarget = 200

    init() {}

    /// Tolerant decoding: settings saved by an older version keep their values, new keys get defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GameSettings()
        quizCategory = (try? c.decodeIfPresent(String.self, forKey: .quizCategory)) ?? d.quizCategory
        quizCount = (try? c.decodeIfPresent(Int.self, forKey: .quizCount)) ?? d.quizCount
        quizDifficulty = (try? c.decodeIfPresent(String.self, forKey: .quizDifficulty)) ?? d.quizDifficulty
        hangmanCategory = (try? c.decodeIfPresent(String.self, forKey: .hangmanCategory)) ?? d.hangmanCategory
        hangmanDifficulty = (try? c.decodeIfPresent(String.self, forKey: .hangmanDifficulty)) ?? d.hangmanDifficulty
        hangmanRounds = (try? c.decodeIfPresent(Int.self, forKey: .hangmanRounds)) ?? d.hangmanRounds
        pbDuration = (try? c.decodeIfPresent(Int.self, forKey: .pbDuration)) ?? d.pbDuration
        pbRounds = (try? c.decodeIfPresent(Int.self, forKey: .pbRounds)) ?? d.pbRounds
        pbCategories = (try? c.decodeIfPresent([String].self, forKey: .pbCategories)) ?? d.pbCategories
        dominoTarget = (try? c.decodeIfPresent(Int.self, forKey: .dominoTarget)) ?? d.dominoTarget
        crazyTarget = (try? c.decodeIfPresent(Int.self, forKey: .crazyTarget)) ?? d.crazyTarget
        novaTarget = (try? c.decodeIfPresent(Int.self, forKey: .novaTarget)) ?? d.novaTarget
    }

    static let quizCounts = [5, 10, 15, 20, 30]
    static let levels: [(String, String)] = [("easy", "Facile"), ("medium", "Moyen"), ("hard", "Difficile")]

    /// Body sent to the server for one game.
    func json(for kind: GameKind) -> JSONValue {
        switch kind {
        case .quiz: ["category": .string(quizCategory), "count": .number(Double(quizCount)), "difficulty": .string(quizDifficulty)]
        case .hangman: ["category": .string(hangmanCategory), "difficulty": .string(hangmanDifficulty), "rounds": .number(Double(hangmanRounds))]
        case .petitBac: ["duration": .number(Double(pbDuration)), "rounds": .number(Double(pbRounds)), "categories": .array(pbCategories.map { .string($0) })]
        case .dominoes: ["target": .number(Double(dominoTarget))]
        case .crazyEights: ["target": .number(Double(crazyTarget))]
        case .novaColor: ["target": .number(Double(novaTarget))]
        default: .null
        }
    }

    /// Reads the settings a room was created with (server already normalised them).
    mutating func merge(_ v: JSONValue, kind: GameKind) {
        switch kind {
        case .quiz:
            if let c = v["category"].string { quizCategory = c }
            if let n = v["count"].int { quizCount = n }
            if let d = v["difficulty"].string { quizDifficulty = d }
        case .hangman:
            if let c = v["category"].string { hangmanCategory = c }
            if let d = v["difficulty"].string { hangmanDifficulty = d }
            if let r = v["rounds"].int { hangmanRounds = r }
        case .petitBac:
            if let d = v["duration"].int { pbDuration = d }
            if let r = v["rounds"].int { pbRounds = r }
            let cats = v["categories"].strings
            if (4...8).contains(cats.count) { pbCategories = cats }
        case .dominoes:
            if let t = v["target"].int { dominoTarget = t }
        case .crazyEights:
            if let t = v["target"].int { crazyTarget = t }
        case .novaColor:
            if let t = v["target"].int { novaTarget = t }
        default: break
        }
    }

    /// One line summary shown in lobbies.
    func summary(for kind: GameKind) -> String {
        let level = { (k: String) in Self.levels.first { $0.0 == k }?.1 ?? "Mélangée" }
        switch kind {
        case .quiz:
            return "\(QuizBank.label(quizCategory)) · \(quizCount) questions · \(level(quizDifficulty))"
        case .hangman:
            return "\(HangmanRules.label(hangmanCategory)) · \(level(hangmanDifficulty)) · \(hangmanRounds) mots"
        case .petitBac:
            return "\(pbRounds) manches · \(pbDuration) s · \(pbCategories.count) catégories"
        case .dominoes:
            return "Partie en \(dominoTarget) points"
        case .crazyEights:
            return "Partie en \(crazyTarget) points"
        case .novaColor:
            return "Partie en \(novaTarget) points"
        default: return ""
        }
    }

    static var saved: GameSettings {
        get {
            guard let d = UserDefaults.standard.data(forKey: "game.settings.v1"),
                  let s = try? JSONDecoder().decode(GameSettings.self, from: d) else { return GameSettings() }
            return s
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "game.settings.v1") }
    }
}

/// Pickers for a game's settings, used before a solo game, when inviting, and by the host before a rematch.
struct GameSettingsForm: View {
    let kind: GameKind
    @Binding var settings: GameSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch kind {
            case .quiz: quiz
            case .hangman: hangman
            case .petitBac: petitBac
            case .dominoes: dominoes
            case .crazyEights:
                title("Objectif")
                chips([(100, "100 points"), (200, "200 points")], selection: $settings.crazyTarget, tint: Nova.cyan)
                Text("Le premier qui vide sa main marque les points des cartes restées chez les autres.")
                    .font(.caption).foregroundStyle(Nova.secondary)
            case .novaColor:
                title("Objectif")
                chips([(100, "100"), (200, "200"), (300, "300 points")], selection: $settings.novaTarget, tint: Nova.pink)
                Text("Chiffres = leur valeur, Passe / Inversion / +2 = 20, jokers = 50.")
                    .font(.caption).foregroundStyle(Nova.secondary)
            default: EmptyView()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(20)
    }

    private func title(_ s: String) -> some View {
        Text(s.uppercased()).font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Nova.secondary)
    }

    private func chips<T: Hashable>(_ items: [(T, String)], selection: Binding<T>, tint: Color) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.0) { value, label in
                    let on = selection.wrappedValue == value
                    Button {
                        Haptics.tap()
                        selection.wrappedValue = value
                    } label: {
                        Text(label).font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Nova.bg : .white)
                            .padding(.horizontal, 14).frame(height: 34)
                            .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.07)), in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? Color.clear : Color.white.opacity(0.1)))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .scrollClipDisabled()
    }

    private var levelsWithMix: [(String, String)] { GameSettings.levels + [("mix", "Mélangée")] }

    @ViewBuilder private var quiz: some View {
        title("Catégorie")
        chips([("mix", "Mélange")] + QuizBank.categories.map { ($0.key, $0.label) }, selection: $settings.quizCategory, tint: Nova.violet)
        title("Questions")
        chips(GameSettings.quizCounts.map { ($0, "\($0)") }, selection: $settings.quizCount, tint: Nova.cyan)
        title("Difficulté")
        chips(levelsWithMix, selection: $settings.quizDifficulty, tint: Nova.pink)
        let available = QuizBank.available(category: settings.quizCategory, difficulty: settings.quizDifficulty)
        if available < settings.quizCount {
            Text("Seulement \(available) questions de ce niveau dans ce thème : la partie sera complétée avec le niveau le plus proche.")
                .font(.caption).foregroundStyle(Nova.secondary)
        }
    }

    @ViewBuilder private var hangman: some View {
        title("Thème des mots")
        chips([("mix", "Mélange")] + HangmanRules.categories, selection: $settings.hangmanCategory, tint: Nova.amber)
        title("Longueur des mots")
        chips([("easy", "Courts"), ("medium", "Moyens"), ("hard", "Longs")], selection: $settings.hangmanDifficulty, tint: Nova.pink)
        title("Mots par partie (en ligne)")
        chips([(3, "3 mots"), (5, "5 mots")], selection: $settings.hangmanRounds, tint: Nova.cyan)
    }

    @ViewBuilder private var petitBac: some View {
        title("Manches")
        chips([(3, "3"), (5, "5")], selection: $settings.pbRounds, tint: Nova.mint)
        title("Temps par manche")
        chips([(60, "60 s"), (90, "90 s"), (120, "120 s")], selection: $settings.pbDuration, tint: Nova.cyan)
        title("Catégories (4 à 8)")
        FlowChips(items: PetitBacRules.categories, selected: settings.pbCategories) { key in
            var cats = settings.pbCategories
            if let i = cats.firstIndex(of: key) {
                guard cats.count > 4 else { Haptics.error(); return }
                cats.remove(at: i)
            } else {
                guard cats.count < 8 else { Haptics.error(); return }
                cats.append(key)
            }
            Haptics.tap()
            settings.pbCategories = PetitBacRules.categories.map(\.0).filter(cats.contains)
        }
    }

    @ViewBuilder private var dominoes: some View {
        title("Objectif")
        chips([(50, "50 points"), (100, "100 points")], selection: $settings.dominoTarget, tint: Nova.amber)
        Text("Le premier qui vide sa main marque les points restant chez les autres.")
            .font(.caption).foregroundStyle(Nova.secondary)
    }
}

/// Wrapping multi-select chips.
struct FlowChips: View {
    let items: [(String, String)]
    let selected: [String]
    let toggle: (String) -> Void
    var body: some View {
        let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(items, id: \.0) { key, label in
                let on = selected.contains(key)
                Button { toggle(key) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.caption.weight(.bold))
                        Text(label).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Nova.bg : .white)
                    .frame(maxWidth: .infinity).frame(height: 34)
                    .background(on ? AnyShapeStyle(Nova.mint) : AnyShapeStyle(Color.white.opacity(0.07)), in: Capsule())
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}

// MARK: - Scores

nonisolated struct GameScoreRow: Decodable, Identifiable, Sendable {
    let userId: UUID
    let best: Int
    let profile: Profile?
    var id: UUID { userId }
    enum CodingKeys: String, CodingKey {
        case best, profile
        case userId = "user_id"
    }
}

/// Local best scores (instant, offline) mirrored to the server leaderboard.
enum ScoreStore {
    static func best(_ kind: GameKind) -> Int { UserDefaults.standard.integer(forKey: "game.best.\(kind.rawValue)") }

    /// Returns true when this is a new personal best.
    @discardableResult
    static func record(_ kind: GameKind, score: Int, detail: JSONValue = .object([:])) -> Bool {
        let isBest = score > best(kind)
        if isBest { UserDefaults.standard.set(score, forKey: "game.best.\(kind.rawValue)") }
        if let key = kind.scoreKey {
            Task {
                do { try await API.recordSoloGame(key, score: score, detail: detail) }
                catch { print("[NovaMeet] solo game history upload failed: \(error)") }
                if score > 0 {
                    do { _ = try await API.submitGameScore(key, score: score) }
                    catch { print("[NovaMeet] score upload failed: \(error)") }
                }
            }
            if score > 0 { GameCenterManager.shared.submit(score: score, for: kind) }
        }
        return isBest
    }
}

extension API {
    static func submitGameScore(_ game: String, score: Int) async throws -> Int {
        struct P: Encodable { let game_kind: String; let score: Int }
        return try await db.rpc("submit_game_score", params: P(game_kind: game, score: score)).execute().value
    }

    static func leaderboard(_ game: String, among ids: [UUID]? = nil) async throws -> [GameScoreRow] {
        var q = db.from("game_scores").select("user_id, best, profile:profiles!game_scores_user_id_fkey(*)").eq("game", value: game)
        if let ids { q = q.in("user_id", values: ids.map(\.uuidString)) }
        return try await q.order("best", ascending: false).limit(50).execute().value
    }

    static func sendScoreChallenge(to friend: UUID, game: String, score: Int) async throws {
        struct P: Encodable { let friend: UUID; let game_kind: String; let score: Int }
        try await db.rpc("send_score_challenge", params: P(friend: friend, game_kind: game, score: score)).execute()
    }

    /// People I can invite: those I follow and those I talk with.
    static func gameFriends() async throws -> [Profile] {
        let me = try me()
        var ids = Set(try await followingIds())
        if let convs = try? await conversations() {
            for c in convs { for m in c.conversationMembers where m.userId != me { ids.insert(m.userId) } }
        }
        return try await profiles(ids: Array(ids)).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

func friendlyGameMessage(_ error: Error) -> String {
    let lower = String(describing: error).lowercased()
    if lower.contains("must follow you") { return "Vous pourrez inviter cette personne quand elle vous suivra ou vous aura écrit." }
    if lower.contains("too many invites") { return "Trop d'invitations en peu de temps. Patientez quelques minutes." }
    if lower.contains("not your turn") { return "Ce n'est pas votre tour." }
    if lower.contains("column is") { return "Cette colonne est pleine." }
    if lower.contains("already played") { return "Vous avez déjà joué cette manche." }
    if lower.contains("match is over") { return "La partie est terminée." }
    if lower.contains("match unavailable") || lower.contains("match not found") { return "Partie indisponible." }
    if lower.contains("illegal move") { return "Ce coup n'est pas permis." }
    if lower.contains("invalid score") { return "Score refusé par le serveur." }
    if lower.contains("card already open") { return "Cette carte est déjà retournée." }
    if lower.contains("card not in your hand") { return "Cette carte n'est plus dans votre main." }
    if lower.contains("choose a color") { return "Choisissez une couleur pour cette carte." }
    if lower.contains("already drew") { return "Vous avez déjà pioché : jouez la carte ou passez." }
    if lower.contains("invalid card") { return "Cette carte n'est pas disponible." }
    if lower.contains("only the host can start") { return "Seul l'hôte peut lancer la partie." }
    if lower.contains("at least 2 players") { return "Il faut au moins 2 joueurs pour commencer." }
    if lower.contains("invitation expired") { return "Cette invitation a expiré." }
    if lower.contains("already started or closed") { return "La partie a déjà commencé ou est fermée." }
    if lower.contains("game is not running") { return "La partie n'est pas en cours." }
    if lower.contains("too early") { return "Patientez encore un peu avant de réclamer." }
    if lower.contains("it is your turn") { return "C'est à vous de jouer." }
    if lower.contains("too late") { return "Trop tard pour cette question." }
    if lower.contains("already answered") { return "Vous avez déjà répondu." }
    if lower.contains("already rolled") { return "Vous avez déjà lancé le dé." }
    if lower.contains("the game changed") { return "La partie a changé entre-temps, réessayez." }
    if lower.contains("invite between") { return "Choisissez le bon nombre d'amis pour ce jeu." }
    if lower.contains("not a player") { return "Vous ne participez pas à cette partie." }
    if lower.contains("only the host can change") { return "Seul l'hôte peut changer les réglages." }
    if lower.contains("game is running") { return "Impossible pendant la partie." }
    if lower.contains("invalid letter") { return "Lettre non valide." }
    if lower.contains("letter already played") { return "Lettre déjà jouée." }
    if lower.contains("round over for you") { return "Ce mot est terminé pour vous." }
    if lower.contains("already sent") { return "Grille déjà envoyée." }
    if lower.contains("cannot vote for yourself") { return "Vous ne pouvez pas voter pour vous-même." }
    if lower.contains("nothing to vote") { return "Rien à voter ici." }
    if lower.contains("tile not in your hand") { return "Cette tuile n'est pas dans votre main." }
    if lower.contains("you can play") { return "Vous avez un coup jouable." }
    if lower.contains("pile is empty") { return "La pioche est vide." }
    if lower.contains("draw first") { return "Piochez d'abord." }
    if lower.contains("hand not ready") { return "Distribution en cours, réessayez." }
    if lower.contains("round over") { return "La manche est terminée." }
    if lower.contains("rematch expired") || lower.contains("rematch closed") { return "La revanche n'est plus disponible." }
    return friendlyMessage(error)
}

// MARK: - Shared UI

/// Background + navigation chrome shared by every game screen.
struct GameScreen<Content: View>: View {
    let title: String
    var kind: GameKind? = nil
    var onRestart: (() -> Void)?
    @ViewBuilder var content: () -> Content
    @State private var sounds = SoundCenter.shared

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.55)
            GameStageBackdrop(tints: kind.map { [$0.theme.primary, $0.theme.accent] } ?? [Nova.cyan, Nova.violet])
            content()
                .transition(.opacity)
        }
        .onAppear { Haptics.soft() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    if !sounds.enabled { sounds.enabled = true; sounds.games = true } else { sounds.games.toggle() }
                    if sounds.games { GameSFX.shared.play(.tap) }
                } label: {
                    Image(systemName: sounds.enabled && sounds.games ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(sounds.enabled && sounds.games ? "Couper les sons du jeu" : "Activer les sons du jeu")
            }
            if let onRestart {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.tap()
                        onRestart()
                    } label: { Image(systemName: "arrow.counterclockwise") }
                    .accessibilityLabel("Recommencer")
                }
            }
        }
    }
}

/// Small rounded counter used in game HUDs.
struct ScorePill: View {
    let label: String
    let value: String
    var highlight: Bool = false
    var body: some View {
        VStack(spacing: 2) {
            Text(label.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Nova.secondary)
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glass(16, glow: highlight)
    }
}

/// End-of-game card.
struct GameOverCard: View {
    let title: String
    var subtitle: String = ""
    var score: Int?
    var newBest = false
    var kind: GameKind?
    let onReplay: () -> Void
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var challenge = false
    @State private var appeared = false

    /// Loss titles get a soft descending cue; every other ending (a winner, a record, a finished grid) celebrates.
    private var isLoss: Bool {
        let t = title.lowercased()
        return ["l'ia gagne", "pendu", "partie terminée", "plus de coups"].contains { t.contains($0) }
            || (!newBest && t.hasSuffix("gagne") && !t.hasPrefix("joueur"))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            if !isLoss { NeonConfetti(colors: kind?.theme.confettiColors ?? [Nova.cyan, Nova.blue, Nova.violet, Nova.pink, Nova.amber, Nova.mint]).ignoresSafeArea() }
            VStack(spacing: 14) {
                if let kind {
                    // Attenuated cover banner at the top of the card (was: the
                    // theme's end icon on a gradient circle). Static here — the
                    // celebration around it already moves — and dimmed/desaturated
                    // on a loss so the banner stays a backdrop, not a trophy.
                    GameCoverArt(kind: kind, radius: 20, animated: false)
                        .aspectRatio(16.0 / 6.5, contentMode: .fit)
                        .opacity(isLoss ? 0.5 : 0.92)
                        .saturation(isLoss ? 0.35 : 1)
                        .overlay {
                            LinearGradient(colors: [.clear, .black.opacity(isLoss ? 0.4 : 0.22)],
                                           startPoint: .top, endPoint: .bottom)
                                .allowsHitTesting(false)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: kind.theme.glow.opacity(appeared ? 0.5 : 0), radius: 16)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(kind.title)
                    .accessibilityAddTraits(.isImage)
                }
                Text(title).font(.system(size: 30, weight: .heavy)).foregroundStyle(kind?.theme.titleGradient ?? Nova.gradient)
                    .multilineTextAlignment(.center)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
                }
                if let score {
                    Text("\(score)").font(.system(size: 46, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    if newBest {
                        Label("Nouveau record", systemImage: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                    }
                }
                GradientButton(title: "Rejouer") { onReplay() }
                if let kind, kind.scoreKey != nil, let score, score > 0 {
                    Button { challenge = true } label: {
                        Label("Défier un ami", systemImage: "trophy.fill").font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 48).glass(24)
                    }
                    .buttonStyle(PressableStyle())
                }
                Button("Menu des jeux") { router.backToGames() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.secondary).padding(.top, 2)
            }
            .padding(24)
            .glass(28, glow: true)
            .scaleEffect(appeared ? 1 : 0.88)
            .offset(y: appeared ? 0 : 16)
            .opacity(appeared ? 1 : 0)
            .shadow(color: (kind?.theme.glow ?? (isLoss ? Nova.violet : Nova.cyan)).opacity(appeared ? 0.35 : 0), radius: 30)
            .padding(28)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.92)))
        .onAppear {
            if reduceMotion { appeared = true }
            else { withAnimation(.spring(response: 0.52, dampingFraction: 0.66)) { appeared = true } }
            GameSFX.shared.play(isLoss ? .lose : .win)
            if isLoss { Haptics.error() } else { Haptics.success() }
        }
        .sheet(isPresented: $challenge) {
            if let kind, let key = kind.scoreKey, let score {
                FriendPickerSheet(title: "Défier un ami", actionTitle: "Défier") { friend in
                    try await API.sendScoreChallenge(to: friend.id, game: key, score: score)
                    return "Défi envoyé à \(friend.name)"
                }
            }
        }
    }
}

/// Lists friends; runs `action` on the chosen one and shows its result.
struct FriendPickerSheet: View {
    let title: String
    let actionTitle: String
    let action: (Profile) async throws -> String
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toast
    @State private var friends: [Profile] = []
    @State private var loading = true
    @State private var busy: UUID?
    @State private var error: String?
    @State private var query = ""

    private var shown: [Profile] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return friends }
        return friends.filter { $0.name.lowercased().contains(q) || $0.username.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Nova.bg.ignoresSafeArea()
                List {
                    if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
                    if loading {
                        ProgressView().tint(Nova.cyan).frame(maxWidth: .infinity).listRowBackground(Color.clear)
                    } else if friends.isEmpty {
                        EmptyState(icon: "person.2", title: "Aucun ami pour l'instant",
                                   message: "Suivez des personnes ou écrivez-leur pour pouvoir les inviter.")
                            .listRowBackground(Color.clear)
                    }
                    ForEach(shown) { p in
                        HStack(spacing: 12) {
                            Avatar(url: p.avatarURL, name: p.name, size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Text("@\(p.username)").font(.caption).foregroundStyle(Nova.secondary)
                            }
                            Spacer()
                            Button {
                                Task { await run(p) }
                            } label: {
                                Group {
                                    if busy == p.id { ProgressView().tint(.white) } else { Text(actionTitle) }
                                }
                                .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(Nova.gradient, in: Capsule())
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(busy != nil)
                        }
                        .listRowBackground(Color.white.opacity(0.04))
                    }
                }
                .scrollContentBackground(.hidden)
                .searchable(text: $query, prompt: "Rechercher un ami")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .task {
                do { friends = try await API.gameFriends() } catch { self.error = friendlyMessage(error) }
                loading = false
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func run(_ p: Profile) async {
        busy = p.id
        defer { busy = nil }
        do {
            let message = try await action(p)
            toast.show(message)
            dismiss()
        } catch {
            self.error = friendlyGameMessage(error)
            Haptics.error()
        }
    }
}

/// Animated die face used by Ludo and Snakes & Ladders.
struct DieView: View {
    let value: Int
    var rolling = false
    var tint: Color = Nova.cyan
    var body: some View {
        Image(systemName: "die.face.\(min(max(value, 1), 6)).fill")
            .font(.system(size: 50, weight: .regular))
            .foregroundStyle(.white, tint.opacity(0.85))
            .rotationEffect(.degrees(rolling ? 360 : 0))
            .rotation3DEffect(.degrees(rolling ? 540 : 0), axis: (x: 1, y: 0.4, z: 0), perspective: 0.45)
            .scaleEffect(rolling ? 0.85 : 1)
            .shadow(color: tint.opacity(0.6), radius: 10)
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: rolling)
            .onChange(of: rolling) { _, now in if now { GameSFX.shared.play(.dice) } }
            .accessibilityLabel("Dé : \(value)")
    }
}

/// Swipe direction helper for Snake and 2048.
enum SwipeDir { case up, down, left, right }

extension DragGesture.Value {
    var swipe: SwipeDir? {
        let dx = translation.width, dy = translation.height
        guard max(abs(dx), abs(dy)) > 18 else { return nil }
        return abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
    }
}
