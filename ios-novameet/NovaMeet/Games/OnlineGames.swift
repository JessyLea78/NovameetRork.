import SwiftUI
import Supabase

// MARK: - Model

nonisolated struct RPSRound: Codable, Hashable, Sendable {
    let r: Int
    let h: String
    let g: String
    let w: String
}

nonisolated struct GameState: Codable, Hashable, Sendable {
    var board: [Int]?
    var last: Int?
    var round: Int?
    var hostScore: Int?
    var guestScore: Int?
    var played: [String]?
    var history: [RPSRound]?
    enum CodingKeys: String, CodingKey {
        case board, last, round, played, history
        case hostScore = "host_score"
        case guestScore = "guest_score"
    }
}

/// One row of `public.game_matches`. Every move is validated by the server.
nonisolated struct GameMatch: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let game: String
    let hostId: UUID
    let guestId: UUID
    let status: String
    let state: GameState
    let turnId: UUID?
    let winnerId: UUID?
    let endReason: String?
    let moveCount: Int
    let createdAt: Date
    let lastMoveAt: Date

    enum CodingKeys: String, CodingKey {
        case id, game, status, state
        case hostId = "host_id"
        case guestId = "guest_id"
        case turnId = "turn_id"
        case winnerId = "winner_id"
        case endReason = "end_reason"
        case moveCount = "move_count"
        case createdAt = "created_at"
        case lastMoveAt = "last_move_at"
    }

    func opponent(of me: UUID) -> UUID { me == hostId ? guestId : hostId }
    func mark(of me: UUID) -> Int { me == hostId ? 1 : 2 }
    var isOpen: Bool { status == "active" || (status == "invited" && createdAt > Date().addingTimeInterval(-600)) }

    func summary(for me: UUID, opponentName: String) -> String {
        switch status {
        case "invited": return me == hostId ? "En attente de \(opponentName)" : "\(opponentName) vous invite"
        case "active":
            if game == "rps" { return "Manche \(state.round ?? 1)" }
            return turnId == me ? "À vous de jouer" : "Au tour de \(opponentName)"
        default: return "Terminée"
        }
    }
}

nonisolated struct GameHistoryResult: Codable, Hashable, Sendable, Identifiable {
    let userId: UUID
    let seat: Int
    let score: Double
    let points: Double
    let result: String
    var id: UUID { userId }
    enum CodingKeys: String, CodingKey {
        case seat, score, points, result
        case userId = "user_id"
    }
}

/// Immutable per-match snapshot shared to participants and synchronized by Postgres.
nonisolated struct GameHistoryEntry: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    let sourceKind: String
    let sourceId: UUID
    let sequence: Int
    let game: String
    let startedAt: Date
    let finishedAt: Date
    let winnerId: UUID?
    let endReason: String?
    let participants: [UUID]
    let results: [GameHistoryResult]
    let detail: JSONValue
    enum CodingKeys: String, CodingKey {
        case id, sequence, game, participants, results, detail
        case sourceKind = "source_kind"
        case sourceId = "source_id"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case winnerId = "winner_id"
        case endReason = "end_reason"
    }
}

nonisolated struct GameMove: Encodable, Sendable {
    var cell: Int?
    var col: Int?
    var pick: String?
}

extension API {
    static func createGameInvite(to guest: UUID, game: String) async throws -> GameMatch {
        struct P: Encodable { let guest: UUID; let game_kind: String }
        return try await db.rpc("create_game_invite", params: P(guest: guest, game_kind: game)).execute().value
    }

    static func respondGameInvite(_ id: UUID, accept: Bool) async throws -> GameMatch {
        struct P: Encodable { let target: UUID; let accept: Bool }
        return try await db.rpc("respond_game_invite", params: P(target: id, accept: accept)).execute().value
    }

    static func playGameMove(_ id: UUID, _ move: GameMove) async throws -> GameMatch {
        struct P: Encodable { let target: UUID; let move: GameMove }
        return try await db.rpc("play_game_move", params: P(target: id, move: move)).execute().value
    }

    static func leaveGame(_ id: UUID) async throws -> GameMatch {
        struct P: Encodable { let target: UUID }
        return try await db.rpc("leave_game", params: P(target: id)).execute().value
    }

    static func claimGameTimeout(_ id: UUID) async throws -> GameMatch {
        struct P: Encodable { let target: UUID }
        return try await db.rpc("claim_game_timeout", params: P(target: id)).execute().value
    }

    static func gameMatch(_ id: UUID) async throws -> GameMatch? {
        let rows: [GameMatch] = try await db.from("game_matches").select().eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    static func openGameMatches() async throws -> [GameMatch] {
        let me = try me().uuidString
        let rows: [GameMatch] = try await db.from("game_matches").select()
            .or("host_id.eq.\(me),guest_id.eq.\(me)")
            .in("status", values: ["invited", "active"])
            .order("last_move_at", ascending: false).limit(20).execute().value
        return rows.filter(\.isOpen)
    }

    static func recordSoloGame(_ game: String, score: Int, detail: JSONValue = .object([:])) async throws {
        struct P: Encodable {
            let p_source_id: UUID
            let p_game: String
            let p_score: Int
            let p_detail: JSONValue
        }
        try await db.rpc("record_solo_game_history", params: P(p_source_id: UUID(), p_game: game, p_score: score, p_detail: detail)).execute()
    }

    /// RLS returns only durable history rows that contain the signed-in account as a participant.
    static func gameHistory(game: String? = nil, limit: Int = 100) async throws -> [GameHistoryEntry] {
        let uid = try me().uuidString
        let boundedLimit = max(1, min(limit, 200))
        if let game {
            return try await db.from("game_history").select()
                .contains("participants", value: [uid])
                .eq("game", value: game)
                .order("finished_at", ascending: false)
                .limit(boundedLimit)
                .execute().value
        }
        return try await db.from("game_history").select()
            .contains("participants", value: [uid])
            .order("finished_at", ascending: false)
            .limit(boundedLimit)
            .execute().value
    }

    static func pendingGameInvites() async throws -> [GameMatch] {
        let me = try me().uuidString
        let rows: [GameMatch] = try await db.from("game_matches").select()
            .eq("guest_id", value: me).eq("status", value: "invited")
            .gt("created_at", value: iso(Date().addingTimeInterval(-600)))
            .order("created_at", ascending: false).limit(1).execute().value
        return rows
    }

    /// Push alert to the invited friend (sound follows their preferences).
    static func notifyGameInvite(_ match: UUID) {
        Task.detached {
            struct Body: Encodable { let match_id: String }
            _ = try? await Supa.client.functions.invoke("push", options: FunctionInvokeOptions(method: .post, body: Body(match_id: match.uuidString.lowercased())))
        }
    }
}

// MARK: - Incoming invites

@Observable
final class GameInviteCenter {
    static let shared = GameInviteCenter()
    var incoming: GameMatch?
    var host: Profile?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    @MainActor func receive(_ match: GameMatch) async {
        guard match.status == "invited", match.guestId == (try? API.me()),
              match.createdAt > Date().addingTimeInterval(-600), incoming?.id != match.id else { return }
        host = try? await API.profile(match.hostId)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { incoming = match }
        SoundCenter.shared.play(.invite)
        GameFeedback.success()
        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            withAnimation { if self.incoming?.id == match.id { self.incoming = nil } }
        }
    }

    func checkPending() async {
        guard let m = try? await API.pendingGameInvites().first else { return }
        await receive(m)
    }

    func clear() {
        withAnimation { incoming = nil }
        dismissTask?.cancel()
    }
}

struct GameInviteBanner: View {
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @State private var center = GameInviteCenter.shared
    @State private var busy = false

    var body: some View {
        VStack {
            if let match = center.incoming {
                let kind = GameKind.fromOnline(match.game)
                HStack(spacing: 12) {
                    Avatar(url: center.host?.avatarURL, name: center.host?.name ?? "?", size: 44)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "gamecontroller.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(4).background(Nova.violet, in: Circle())
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(center.host?.name ?? "Un ami").font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                        Text("vous invite : \(kind?.title ?? "jeu")").font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button { Task { await respond(match, accept: false) } } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 38, height: 38).background(Nova.danger.opacity(0.85), in: Circle())
                    }
                    .accessibilityLabel("Refuser")
                    Button { Task { await respond(match, accept: true) } } label: {
                        Group {
                            if busy { ProgressView().tint(.white) } else { Text("Jouer").font(.subheadline.weight(.bold)) }
                        }
                        .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 38)
                        .background(Nova.gradient, in: Capsule())
                    }
                    .accessibilityLabel("Accepter l'invitation")
                }
                .buttonStyle(PressableStyle())
                .disabled(busy)
                .padding(12)
                .glass(24, glow: true)
                .padding(.horizontal, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer()
        }
        .padding(.top, 6)
    }

    private func respond(_ match: GameMatch, accept: Bool) async {
        busy = true
        defer { busy = false }
        do {
            let updated = try await API.respondGameInvite(match.id, accept: accept)
            center.clear()
            if accept {
                if updated.status == "active" { router.openGame(.onlineMatch(updated.id)) }
                else { toast.show("Cette invitation a expiré.", error: true) }
            }
        } catch {
            toast.show(friendlyGameMessage(error), error: true)
        }
    }
}

// MARK: - Online match screen

struct OnlineMatchView: View {
    let matchId: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @State private var match: GameMatch?
    @State private var opponent: Profile?
    @State private var error: String?
    @State private var busy = false
    @State private var confirmLeave = false

    private var me: UUID { (try? API.me()) ?? UUID() }
    private var kind: GameKind? { match.flatMap { GameKind.fromOnline($0.game) } }

    var body: some View {
        GameScreen(title: kind?.title ?? "NovaGames", kind: kind) {
            VStack(spacing: 16) {
                if let error { ErrorBanner(message: error).padding(.horizontal, 16) }
                if let match {
                    players(match)
                    statusLine(match)
                    Spacer(minLength: 0)
                    boardView(match)
                    Spacer(minLength: 0)
                    footer(match)
                } else if error == nil {
                    Spacer()
                    ProgressView().tint(Nova.cyan)
                    Spacer()
                }
            }
            .padding(.vertical, 12)
        }
        .navigationBarBackButtonHidden(match?.status == "active")
        .toolbar {
            if match?.status == "active" {
                ToolbarItem(placement: .topBarLeading) {
                    Button { confirmLeave = true } label: { Label("Quitter", systemImage: "chevron.left") }
                }
            }
        }
        .confirmationDialog("Abandonner la partie ?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Abandonner", role: .destructive) { Task { await leave(thenDismiss: true) } }
            Button("Continuer à jouer", role: .cancel) {}
        } message: {
            Text("Votre adversaire remportera la partie.")
        }
        .task { await refresh() }
        .task { await listen() }
        .task { await poll() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
    }

    // MARK: Pieces

    private func players(_ m: GameMatch) -> some View {
        let myMark = m.mark(of: me)
        return HStack(spacing: 12) {
            playerChip(name: "Vous", url: nil, mark: myMark, active: m.turnId == me, score: rpsScore(m, mine: true))
            Text("VS").font(.system(size: 14, weight: .heavy)).foregroundStyle(Nova.secondary)
            playerChip(name: opponent?.name ?? "…", url: opponent?.avatarURL, mark: myMark == 1 ? 2 : 1,
                       active: m.turnId == m.opponent(of: me), score: rpsScore(m, mine: false))
        }
        .padding(.horizontal, 16)
    }

    private func rpsScore(_ m: GameMatch, mine: Bool) -> Int? {
        guard m.game == "rps" else { return nil }
        let hostSide = (me == m.hostId) == mine
        return hostSide ? (m.state.hostScore ?? 0) : (m.state.guestScore ?? 0)
    }

    private func playerChip(name: String, url: URL?, mark: Int, active: Bool, score: Int?) -> some View {
        HStack(spacing: 8) {
            Avatar(url: url, name: name, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                if let score {
                    Text("\(score) pt\(score > 1 ? "s" : "")").font(.caption.weight(.bold)).foregroundStyle(Nova.cyan)
                } else {
                    Circle().fill(mark == 1 ? Nova.cyan : Nova.pink).frame(width: 10, height: 10)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .glass(18, glow: active)
        .animation(.easeOut(duration: 0.25), value: active)
    }

    private func statusLine(_ m: GameMatch) -> some View {
        let name = opponent?.name ?? "votre ami"
        let text: String
        switch m.status {
        case "invited":
            text = m.hostId == me ? "Invitation envoyée. En attente de \(name)…" : "\(name) vous invite à jouer."
        case "active":
            if m.game == "rps" {
                let iPlayed = m.state.played?.contains(me.uuidString.lowercased()) ?? false
                text = iPlayed ? "Coup joué. En attente de \(name)…" : "Manche \(m.state.round ?? 1) : choisissez !"
            } else {
                text = m.turnId == me ? "À vous de jouer" : "Au tour de \(name)…"
            }
        case "declined": text = "\(name) a refusé l'invitation."
        case "canceled": text = "Invitation expirée ou annulée."
        default: text = resultText(m, name: name)
        }
        return Text(text)
            .font(.headline).foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .contentTransition(.opacity)
            .animation(.easeOut, value: text)
    }

    private func resultText(_ m: GameMatch, name: String) -> String {
        if m.winnerId == nil { return "Match nul !" }
        let won = m.winnerId == me
        switch m.endReason {
        case "abandon": return won ? "\(name) a quitté la partie. Victoire !" : "Vous avez abandonné."
        case "timeout": return won ? "\(name) n'a pas joué à temps. Victoire !" : "Temps écoulé. Défaite."
        default: return won ? "Victoire !" : "Défaite… Revanche ?"
        }
    }

    @ViewBuilder
    private func boardView(_ m: GameMatch) -> some View {
        let myTurn = m.status == "active" && m.turnId == me && !busy
        switch m.game {
        case "tictactoe":
            TicTacToeBoard(board: m.state.board ?? Array(repeating: 0, count: 9),
                           winning: m.status == "finished" ? TicTacToeAI.winningLine(m.state.board ?? []) : nil,
                           enabled: myTurn) { cell in
                Task { await play(GameMove(cell: cell)) }
            }
            .padding(.horizontal, 28)
        case "connect4":
            Connect4Board(board: m.state.board ?? Array(repeating: 0, count: 42), last: m.state.last,
                          winning: m.status == "finished" ? Connect4AI.winningCells(m.state.board ?? []) : [],
                          enabled: myTurn) { col in
                Task { await play(GameMove(col: col)) }
            }
            .padding(.horizontal, 12)
        default:
            rpsBoard(m)
        }
    }

    private func rpsBoard(_ m: GameMatch) -> some View {
        let iPlayed = m.state.played?.contains(me.uuidString.lowercased()) ?? false
        let isHost = me == m.hostId
        return VStack(spacing: 18) {
            if let last = m.state.history?.last {
                let mine = isHost ? last.h : last.g
                let theirs = isHost ? last.g : last.h
                let outcome = last.w == "draw" ? "Égalité" : ((last.w == "host") == isHost ? "Manche gagnée" : "Manche perdue")
                VStack(spacing: 8) {
                    HStack(spacing: 30) {
                        RPSHand(pick: RPSPick(rawValue: mine) ?? .rock, size: 56)
                        Text("vs").foregroundStyle(Nova.secondary)
                        RPSHand(pick: RPSPick(rawValue: theirs) ?? .rock, size: 56)
                    }
                    Text("Manche \(last.r) : \(outcome)").font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                }
                .id(last.r)
                .transition(.scale.combined(with: .opacity))
            }
            if m.status == "active" {
                RPSPicker(enabled: !iPlayed && !busy) { pick in
                    Task { await play(GameMove(pick: pick.rawValue)) }
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: m.state.history?.count)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func footer(_ m: GameMatch) -> some View {
        VStack(spacing: 10) {
            switch m.status {
            case "invited":
                if m.guestId == me {
                    GradientButton(title: "Accepter", loading: busy) { Task { await respond(true) } }
                    Button("Refuser") { Task { await respond(false) } }.foregroundStyle(Nova.secondary)
                } else {
                    Button("Annuler l'invitation") { Task { await leave(thenDismiss: true) } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.danger)
                }
            case "active":
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let waited = ctx.date.timeIntervalSince(m.lastMoveAt)
                    if waitingForOpponent(m) && waited > 90 {
                        Button("\(opponent?.name ?? "L'adversaire") ne répond plus : réclamer la victoire") {
                            Task { await claimTimeout() }
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                    } else if waitingForOpponent(m) && waited > 30 {
                        Text("Victoire réclamable dans \(max(0, 90 - Int(waited))) s si votre adversaire ne joue pas.")
                            .font(.caption).foregroundStyle(Nova.secondary)
                    }
                }
            case "finished":
                GradientButton(title: "Rejouer ensemble", loading: busy) { Task { await rematch(m) } }
                Button("Menu des jeux") { router.backToGames() }.foregroundStyle(Nova.secondary)
            default:
                Button("Retour") { dismiss() }.foregroundStyle(Nova.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    private func waitingForOpponent(_ m: GameMatch) -> Bool {
        if m.game == "rps" {
            let played = m.state.played ?? []
            return played.contains(me.uuidString.lowercased()) && played.count == 1
        }
        return m.turnId == m.opponent(of: me)
    }

    // MARK: Data

    private func apply(_ new: GameMatch) {
        let old = match
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { match = new }
        if let old, new.moveCount > old.moveCount, new.turnId == me { GameFeedback.soft() }
        if old?.status != "finished" && new.status == "finished" {
            if new.winnerId == me {
                GameFeedback.success()
                GameSFX.shared.play(.win)
                if let kind { GameCenterManager.shared.reportWin(kind, online: true) }
            } else if new.winnerId != nil {
                GameFeedback.error()
                GameSFX.shared.play(.lose)
            }
        }
        if old?.status == "invited" && new.status == "active" { GameFeedback.success() }
    }

    private func refresh() async {
        do {
            guard let m = try await API.gameMatch(matchId) else {
                error = "Partie introuvable."
                return
            }
            if opponent == nil { opponent = try? await API.profile(m.opponent(of: me)) }
            apply(m)
            error = nil
        } catch {
            if match == nil { self.error = friendlyMessage(error) }
        }
    }

    /// Realtime updates while the screen is open; unsubscribed when it closes.
    private func listen() async {
        let ch = Supa.base.channel("match-\(matchId.uuidString.lowercased())-\(UUID().uuidString.prefix(5))")
        let updates = ch.postgresChange(UpdateAction.self, schema: "public", table: "game_matches",
                                        filter: "id=eq.\(matchId.uuidString.lowercased())")
        do { try await ch.subscribeWithError() } catch {
            print("[NovaMeet] match realtime failed: \(error)")
            return
        }
        for await _ in updates {
            await refresh()
        }
        await Supa.base.removeChannel(ch)
    }

    /// Safety net when realtime drops (network switch): a light refresh every 6 s while the match is open.
    private func poll() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            if let m = match, m.status == "active" || m.status == "invited" { await refresh() }
        }
    }

    private func play(_ move: GameMove) async {
        busy = true
        defer { busy = false }
        GameFeedback.tap()
        do { apply(try await API.playGameMove(matchId, move)) }
        catch { toast.show(friendlyGameMessage(error), error: true) }
    }

    private func respond(_ accept: Bool) async {
        busy = true
        defer { busy = false }
        do {
            apply(try await API.respondGameInvite(matchId, accept: accept))
            GameInviteCenter.shared.clear()
            if !accept { dismiss() }
        } catch { toast.show(friendlyGameMessage(error), error: true) }
    }

    private func leave(thenDismiss: Bool) async {
        do { apply(try await API.leaveGame(matchId)) } catch { toast.show(friendlyGameMessage(error), error: true) }
        if thenDismiss { dismiss() }
    }

    private func claimTimeout() async {
        do { apply(try await API.claimGameTimeout(matchId)) } catch { toast.show(friendlyGameMessage(error), error: true) }
    }

    private func rematch(_ m: GameMatch) async {
        busy = true
        defer { busy = false }
        do {
            let new = try await API.createGameInvite(to: m.opponent(of: me), game: m.game)
            API.notifyGameInvite(new.id)
            router.openGame(.onlineMatch(new.id))
        } catch { toast.show(friendlyGameMessage(error), error: true) }
    }
}
