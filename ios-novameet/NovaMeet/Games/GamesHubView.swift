import SwiftUI

/// NovaGames: grid of the 10 games, ongoing online matches, quick access to invites.
struct GamesHubView: View {
    @Environment(Router.self) private var router
    @State private var matches: [GameMatch] = []
    @State private var rooms: [RoomPayload] = []
    @State private var profiles: [UUID: Profile] = [:]
    @State private var appeared = false

    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 260), spacing: 14)]

    var body: some View {
        ZStack {
            NovaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero
                    NavigationLink { GameHistoryView() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath").font(.title3).foregroundStyle(Nova.cyan)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Historique des parties").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                                Text("Résultats, scores et réponses aux Quiz").font(.caption).foregroundStyle(Nova.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Nova.secondary)
                        }
                        .padding(14).glass(18)
                    }
                    .buttonStyle(.plain)
                    ProfileBannerFestive()
                    GameCenterRow()
                    if !matches.isEmpty || !rooms.isEmpty { ongoing }
                    Text("Tous les jeux").font(.title3.weight(.bold)).foregroundStyle(.white)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(Array(GameKind.allCases.enumerated()), id: \.element) { index, kind in
                            NavigationLink(value: Route.gameDetail(kind)) {
                                GameTile(kind: kind)
                            }
                            .buttonStyle(PressableStyle())
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 18)
                            .animation(.spring(response: 0.5, dampingFraction: 0.8).delay(Double(index) * 0.035), value: appeared)
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("NovaGames")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .onAppear { MiniNova.trigger(.games) }
        .task {
            appeared = true
            GameCenterManager.shared.resumeIfEnabled()
            await loadMatches()
        }
    }

    private var hero: some View {
        HStack(spacing: 14) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(LinearGradient(colors: [Nova.violet, Nova.blue], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: Nova.violet.opacity(0.6), radius: 16)
            VStack(alignment: .leading, spacing: 4) {
                Text("NovaGames").font(.system(size: 26, weight: .heavy)).foregroundStyle(Nova.gradient)
                Text("15 jeux gratuits, seul, à plusieurs ou en ligne avec vos amis.")
                    .font(.subheadline).foregroundStyle(Nova.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(24, glow: true)
    }

    private var ongoing: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Parties en cours").font(.title3.weight(.bold)).foregroundStyle(.white)
            ForEach(matches) { m in
                let other = profiles[m.opponent(of: currentUser)]
                Button {
                    router.openGame(.onlineMatch(m.id))
                } label: {
                    HStack(spacing: 12) {
                        Avatar(url: other?.avatarURL, name: other?.name ?? "?", size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GameKind.fromOnline(m.game)?.title ?? m.game).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(m.summary(for: currentUser, opponentName: other?.name ?? "votre ami"))
                                .font(.caption).foregroundStyle(Nova.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
                    }
                    .padding(12)
                    .glass(18)
                }
                .buttonStyle(PressableStyle())
            }
            ForEach(rooms, id: \.room.id) { p in
                let others = p.players.filter { $0.userId != currentUser && $0.status != "declined" && $0.status != "left" }
                Button {
                    router.openGame(.room(p.room.id))
                } label: {
                    HStack(spacing: 12) {
                        HStack(spacing: -12) {
                            ForEach(others.prefix(3), id: \.seat) { o in
                                Avatar(url: profiles[o.userId]?.avatarURL, name: profiles[o.userId]?.name ?? "?", size: 34)
                                    .overlay(Circle().strokeBorder(Nova.bg, lineWidth: 2))
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.room.kind?.title ?? p.room.game).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(roomSummary(p)).font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
                    }
                    .padding(12)
                    .glass(18, glow: p.room.turnSeat != nil && p.players.first { $0.userId == currentUser }?.seat == p.room.turnSeat)
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private func roomSummary(_ p: RoomPayload) -> String {
        let mine = p.players.first { $0.userId == currentUser }
        let n = p.players.filter { $0.status == "joined" }.count
        if p.room.status == "lobby" {
            return mine?.status == "invited" ? "Invitation reçue · touchez pour répondre" : "Salon · \(n) joueur\(n > 1 ? "s" : "") prêt\(n > 1 ? "s" : "")"
        }
        if let t = p.room.turnSeat, p.room.isTurnBased {
            return t == mine?.seat ? "À vous de jouer · \(n) joueurs" : "En cours · \(n) joueurs"
        }
        return "En cours · \(n) joueurs"
    }

    private var currentUser: UUID { (try? API.me()) ?? UUID() }

    private func loadMatches() async {
        async let m = try? API.openGameMatches()
        async let r = try? API.openRooms()
        let (list, roomList) = await (m ?? [], r ?? [])
        matches = list
        rooms = roomList
        let ids = Array(Set(list.map { $0.opponent(of: currentUser) } + roomList.flatMap { $0.players.map(\.userId) }))
        if let ps = try? await API.profiles(ids: ids) {
            profiles = Dictionary(uniqueKeysWithValues: ps.map { ($0.id, $0) })
        }
    }
}

struct GameTile: View {
    let kind: GameKind
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Illustrated cover (was: symbol on a plain gradient). The aspect
            // ratio drives the height from the tile width, so the cover grows
            // on iPad instead of staying a thin 84 pt strip on iPhone-width tiles.
            GameCoverArt(kind: kind, radius: 16)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .shadow(color: kind.theme.glow.opacity(0.45), radius: 12, y: 4)
            Text(kind.title).font(.headline).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
            Text(kind.tagline).font(.caption).foregroundStyle(Nova.secondary).lineLimit(2, reservesSpace: true)
            HStack(spacing: 6) {
                ForEach(kind.modes.filter { $0 != .challenge }, id: \.self) { m in
                    Image(systemName: m.icon).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(m == .online ? Nova.cyan : Nova.secondary)
                }
                Spacer()
                let best = ScoreStore.best(kind)
                if kind.scoreKey != nil && best > 0 {
                    Text("\(best)").font(.caption2.weight(.bold)).foregroundStyle(Nova.cyan)
                }
            }
        }
        .padding(12)
        .glass(22)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kind.title). \(kind.tagline)")
    }
}

/// One game: modes, difficulty, number of players, leaderboard, invites.
struct GameDetailView: View {
    let kind: GameKind
    @Environment(Router.self) private var router
    @State private var difficulty: GameDifficulty = .medium
    @State private var players = 2
    @State private var settings = GameSettings.saved
    @State private var inviting = false
    @State private var roomInviting = false
    @State private var challenging = false
    @State private var board: [GameScoreRow] = []
    @State private var friendsOnly = false
    @State private var boardError: String?

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.7)
            ScrollView {
                VStack(spacing: 18) {
                    header
                    if kind.hasDifficulty && kind.modes.contains(where: { $0 == .vsAI || $0 == .solo }) {
                        Picker("Difficulté", selection: $difficulty) {
                            ForEach(GameDifficulty.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    if kind.maxPlayers > 2 {
                        Stepper("Joueurs : \(players)", value: $players, in: 2...kind.maxPlayers)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(height: 50).glass(18)
                    }
                    if kind.hasSettings {
                        GameSettingsForm(kind: kind, settings: $settings)
                    }
                    if let cards = kind.cardType {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("RÈGLES DU JEU").font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Nova.secondary)
                            CardRulesView(game: cards)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glass(20)
                    }
                    VStack(spacing: 10) {
                        ForEach(kind.modes, id: \.self) { mode in
                            modeButton(mode)
                        }
                    }
                    if let key = kind.scoreKey { leaderboard(key) }
                    if kind == .checkers {
                        InfoBanner(message: "Dames sur plateau 8×8 : prises obligatoires (en avant comme en arrière), rafles enchaînées et dames volantes.", icon: "info.circle.fill")
                    }
                }
                .padding(16)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .sheet(isPresented: $inviting) {
            FriendPickerSheet(title: "Inviter un ami", actionTitle: "Inviter") { friend in
                let match = try await API.createGameInvite(to: friend.id, game: kind.onlineKey ?? "")
                API.notifyGameInvite(match.id)
                await MainActor.run { router.openGame(.onlineMatch(match.id)) }
                return "Invitation envoyée à \(friend.name)"
            }
        }
        .sheet(isPresented: $roomInviting) {
            RoomInviteSheet(kind: kind, settings: settings) { id in router.openGame(.room(id)) }
        }
        .sheet(isPresented: $challenging) {
            if let key = kind.scoreKey {
                FriendPickerSheet(title: "Défier un ami", actionTitle: "Défier") { friend in
                    let best = ScoreStore.best(kind)
                    guard best > 0 else { throw NovaError("Jouez d'abord une partie pour avoir un score à battre.") }
                    try await API.sendScoreChallenge(to: friend.id, game: key, score: best)
                    return "Défi envoyé à \(friend.name)"
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            // Full-width cover banner (was: 96×96 symbol tile). Capped so it
            // stays a banner — not a giant poster — on iPad.
            GameCoverArt(kind: kind, radius: 24)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: 560)
                .shadow(color: kind.theme.glow.opacity(0.55), radius: 18)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind.title)
                .accessibilityAddTraits(.isImage)
            Text(kind.title).font(.system(size: 28, weight: .heavy)).foregroundStyle(.white)
            Text(kind.tagline).font(.subheadline).foregroundStyle(Nova.secondary)
            if kind.scoreKey != nil {
                Text("Record personnel : \(ScoreStore.best(kind))").font(.footnote.weight(.semibold)).foregroundStyle(Nova.cyan)
            }
        }
        .padding(.top, 6)
    }

    private func modeButton(_ mode: GameMode) -> some View {
        Button {
            Haptics.tap()
            if kind.hasSettings { GameSettings.saved = settings }
            switch mode {
            case .online:
                if kind.roomKey != nil { roomInviting = true } else { inviting = true }
            case .challenge: challenging = true
            default:
                router.openGame(.playGame(GameLaunch(kind: kind, mode: mode, difficulty: difficulty, players: mode == .local2 || mode == .vsAI ? players : 1, settings: settings)))
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: mode.icon).font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 40, height: 40)
                    .background(mode == .online ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Color.white.opacity(0.08)), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.title).font(.headline).foregroundStyle(.white)
                    Text(modeHint(mode)).font(.caption).foregroundStyle(Nova.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
            }
            .padding(14)
            .glass(20, glow: mode == .online)
        }
        .buttonStyle(PressableStyle())
    }

    private func modeHint(_ mode: GameMode) -> String {
        switch mode {
        case .solo: kind.scoreKey != nil ? "Score envoyé au classement" : "Entraînement"
        case .vsAI: "Niveau \(difficulty.title.lowercased())"
        case .local2: kind.maxPlayers > 2 ? "Jusqu'à \(kind.maxPlayers) joueurs, chacun son tour" : "Passez-vous le téléphone"
        case .online:
            kind.roomKey == nil ? "Invitation en temps réel, coups vérifiés par le serveur"
            : kind.roomMaxPlayers > 2 ? "Jusqu'à \(kind.roomMaxPlayers - 1) amis, coups vérifiés par le serveur"
            : "Un ami, coups vérifiés par le serveur"
        case .challenge: "Envoyez votre record à battre"
        }
    }

    private func leaderboard(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Classement").font(.title3.weight(.bold)).foregroundStyle(.white)
                Spacer()
                Picker("", selection: $friendsOnly) {
                    Text("Monde").tag(false)
                    Text("Amis").tag(true)
                }
                .pickerStyle(.segmented).frame(width: 150)
            }
            if let boardError { ErrorBanner(message: boardError) }
            if board.isEmpty && boardError == nil {
                Text("Aucun score pour l'instant. Soyez le premier !").font(.subheadline).foregroundStyle(Nova.secondary)
                    .padding(.vertical, 8)
            }
            ForEach(Array(board.enumerated()), id: \.element.id) { i, row in
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(i < 3 ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Nova.secondary))
                        .frame(width: 26)
                    Avatar(url: row.profile?.avatarURL, name: row.profile?.name ?? "?", size: 34)
                    Text(row.profile?.name ?? "Membre").font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer()
                    Text("\(row.best)").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(Nova.cyan)
                }
                .padding(.vertical, 6).padding(.horizontal, 12)
                .background(row.userId == (try? API.me()) ? Nova.violet.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(14)
        .glass(22)
        .task(id: friendsOnly) {
            do {
                var ids: [UUID]?
                if friendsOnly {
                    var list = try await API.followingIds()
                    list.append(try API.me())
                    ids = list
                }
                board = try await API.leaderboard(key, among: ids)
                boardError = nil
            } catch {
                boardError = friendlyMessage(error)
            }
        }
    }
}

/// Routes a launch to its game screen.
struct GamePlayView: View {
    let launch: GameLaunch
    var body: some View {
        switch launch.kind {
        case .snake: SnakeGameView(difficulty: launch.difficulty)
        case .hangman: HangmanGameView(launch: launch)
        case .petitBac: PetitBacGameView(launch: launch)
        case .dominoes: DominoesGameView(launch: launch)
        case .crazyEights, .novaColor: CardGameView(launch: launch)
        case .tictactoe: TicTacToeGameView(launch: launch)
        case .quiz: QuizGameView(launch: launch)
        case .memory: MemoryGameView(launch: launch)
        case .connect4: Connect4GameView(launch: launch)
        case .ludo: LudoGameView(launch: launch)
        case .snakesLadders: SnakesLaddersGameView(launch: launch)
        case .checkers: CheckersGameView(launch: launch)
        case .g2048: Game2048View()
        case .rps: RPSGameView(launch: launch)
        }
    }
}
