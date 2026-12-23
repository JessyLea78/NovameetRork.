import SwiftUI
import Supabase

// Multiplayer rooms (2 to 4 players): Ludo, Snakes & Ladders, Checkers, Memory, Quiz, Snake and 2048 races.
// Every move is validated by the `games` edge function; this screen only renders `game_rooms` and sends moves.

// MARK: - Flexible JSON (room state differs per game)

nonisolated enum JSONValue: Codable, Hashable, Sendable,
    ExpressibleByIntegerLiteral, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(stringLiteral value: String) { self = .string(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, b in b }))
    }
    static func ints(_ values: [Int]) -> JSONValue { .array(values.map { .number(Double($0)) }) }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let d):
            if d == d.rounded(), abs(d) < 1e15 { try c.encode(Int(d)) } else { try c.encode(d) }
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    subscript(key: String) -> JSONValue {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }
    subscript(seat seat: Int) -> JSONValue { self[String(seat)] }

    var int: Int? {
        switch self {
        case .number(let d): Int(d)
        case .string(let s): Int(s)
        default: nil
        }
    }
    var string: String? { if case .string(let s) = self { return s }; return nil }
    var double: Double? {
        switch self { case .number(let d): d; case .string(let s): Double(s); default: nil }
    }
    var bool: Bool { if case .bool(let b) = self { return b }; return false }
    var array: [JSONValue] { if case .array(let a) = self { return a }; return [] }
    var object: [String: JSONValue] { if case .object(let o) = self { return o }; return [:] }
    var isNull: Bool { if case .null = self { return true }; return false }
    var ints: [Int] { array.compactMap(\.int) }
    var strings: [String] { array.compactMap(\.string) }
}

/// Parses Postgres / JavaScript ISO timestamps (fractional seconds are ignored).
nonisolated func parseRoomDate(_ raw: String?) -> Date? {
    guard var s = raw else { return nil }
    if let r = s.range(of: #"\.\d+"#, options: .regularExpression) { s.removeSubrange(r) }
    s = s.replacingOccurrences(of: " ", with: "T")
    if s.hasSuffix("+00") { s += ":00" }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

// MARK: - Model

/// One row of `public.game_rooms`.
nonisolated struct GameRoom: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let game: String
    let hostId: UUID
    let status: String
    let maxPlayers: Int?
    let state: JSONValue
    let turnSeat: Int?
    let version: Int
    let winnerSeat: Int?
    let winnerId: UUID?
    let endReason: String?
    let createdAt: String
    let lastMoveAt: String
    let settings: JSONValue?

    enum CodingKeys: String, CodingKey {
        case id, game, status, state, version, settings
        case hostId = "host_id"
        case maxPlayers = "max_players"
        case turnSeat = "turn_seat"
        case winnerSeat = "winner_seat"
        case winnerId = "winner_id"
        case endReason = "end_reason"
        case createdAt = "created_at"
        case lastMoveAt = "last_move_at"
    }

    var created: Date { parseRoomDate(createdAt) ?? .distantPast }
    var lastMove: Date { parseRoomDate(lastMoveAt) ?? Date() }
    @MainActor var kind: GameKind? { GameKind.fromRoom(game) }
    var lobbyOpen: Bool { status == "lobby" && created > Date().addingTimeInterval(-600) }
    var isOpen: Bool { status == "active" || lobbyOpen }
    var isTurnBased: Bool { ["ludo", "snakes_ladders", "checkers", "memory", "dominoes", "crazy_eights", "novacolor"].contains(game) }
}

/// One row of `public.game_room_players`.
nonisolated struct RoomPlayer: Codable, Hashable, Sendable {
    let roomId: UUID
    let userId: UUID
    let seat: Int
    let status: String
    let score: Int?

    enum CodingKeys: String, CodingKey {
        case seat, status, score
        case roomId = "room_id"
        case userId = "user_id"
    }
}

nonisolated struct RoomPayload: Decodable, Sendable {
    let room: GameRoom
    let players: [RoomPlayer]
}

extension API {
    /// Calls the `games` edge function and surfaces its `{ error }` message.
    static func roomAction(_ body: [String: JSONValue]) async throws -> RoomPayload {
        do {
            return try await Supa.client.functions.invoke("games", options: FunctionInvokeOptions(method: .post, body: body))
        } catch FunctionsError.httpError(_, let data) {
            struct E: Decodable { let error: String }
            throw NovaError((try? JSONDecoder().decode(E.self, from: data))?.error ?? "games failed")
        }
    }

    static func createRoom(game: String, invitees: [UUID], settings: JSONValue = .null) async throws -> RoomPayload {
        var body: [String: JSONValue] = ["action": "create", "game": .string(game),
                                         "invitees": .array(invitees.map { .string($0.uuidString.lowercased()) })]
        if !settings.isNull { body["settings"] = settings }
        return try await roomAction(body)
    }

    /// Host only, in the lobby or between two rounds.
    static func updateRoomSettings(_ id: UUID, _ settings: JSONValue) async throws -> RoomPayload {
        try await roomAction(["action": "settings", "room_id": .string(id.uuidString.lowercased()), "settings": settings])
    }

    /// My hidden data for the current round (word mask, domino hand). RLS: own row only.
    static func roomPrivate(_ id: UUID) async throws -> JSONValue {
        nonisolated struct Row: Decodable, Sendable { let data: JSONValue }
        let rows: [Row] = try await db.from("game_room_private").select("data")
            .eq("room_id", value: id.uuidString.lowercased())
            .eq("user_id", value: try me().uuidString.lowercased())
            .limit(1).execute().value
        return rows.first?.data ?? .null
    }

    static func roomMove(_ id: UUID, _ move: JSONValue) async throws -> RoomPayload {
        try await roomAction(["action": "move", "room_id": .string(id.uuidString.lowercased()), "move": move])
    }

    static func roomSimple(_ action: String, _ id: UUID, accept: Bool? = nil) async throws -> RoomPayload {
        var body: [String: JSONValue] = ["action": .string(action), "room_id": .string(id.uuidString.lowercased())]
        if let accept { body["accept"] = .bool(accept) }
        return try await roomAction(body)
    }

    static func pingRoom(_ id: UUID) async {
        nonisolated struct Ok: Decodable, Sendable { let ok: Bool }
        let body: [String: JSONValue] = ["action": "ping", "room_id": .string(id.uuidString.lowercased())]
        _ = try? await Supa.client.functions.invoke("games", options: FunctionInvokeOptions(method: .post, body: body)) as Ok
    }

    /// Reads a room and its players directly (RLS: members only).
    static func roomPayload(_ id: UUID) async throws -> RoomPayload? {
        let idS = id.uuidString.lowercased()
        let rooms: [GameRoom] = try await db.from("game_rooms").select().eq("id", value: idS).limit(1).execute().value
        guard let room = rooms.first else { return nil }
        let players: [RoomPlayer] = try await db.from("game_room_players").select().eq("room_id", value: idS).order("seat").execute().value
        return RoomPayload(room: room, players: players)
    }

    /// Rooms I am part of that are waiting for players or running.
    static func openRooms() async throws -> [RoomPayload] {
        let me = try me().uuidString.lowercased()
        let mine: [RoomPlayer] = try await db.from("game_room_players").select()
            .eq("user_id", value: me).in("status", values: ["joined", "invited"])
            .order("room_id").limit(40).execute().value
        guard !mine.isEmpty else { return [] }
        let rooms: [GameRoom] = try await db.from("game_rooms").select()
            .in("id", values: mine.map { $0.roomId.uuidString.lowercased() })
            .in("status", values: ["lobby", "active"])
            .order("last_move_at", ascending: false).limit(20).execute().value
        let open = rooms.filter(\.isOpen)
        guard !open.isEmpty else { return [] }
        let players: [RoomPlayer] = try await db.from("game_room_players").select()
            .in("room_id", values: open.map { $0.id.uuidString.lowercased() }).execute().value
        return open.map { r in RoomPayload(room: r, players: players.filter { $0.roomId == r.id }.sorted { $0.seat < $1.seat }) }
    }

    static func pendingRoomInvite() async throws -> UUID? {
        let me = try me().uuidString.lowercased()
        let rows: [RoomPlayer] = try await db.from("game_room_players").select()
            .eq("user_id", value: me).eq("status", value: "invited").limit(10).execute().value
        for row in rows {
            if let p = try? await roomPayload(row.roomId), p.room.lobbyOpen { return row.roomId }
        }
        return nil
    }

    /// Push alert to every invited friend (sound follows their preferences).
    static func notifyRoomInvite(_ room: UUID) {
        Task.detached {
            struct Body: Encodable { let room_id: String }
            _ = try? await Supa.client.functions.invoke("push", options: FunctionInvokeOptions(method: .post, body: Body(room_id: room.uuidString.lowercased())))
        }
    }
}

// MARK: - Incoming room invites

@Observable
final class RoomInviteCenter {
    static let shared = RoomInviteCenter()
    var incoming: GameRoom?
    var host: Profile?
    var playerCount = 2
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    @MainActor func receive(_ roomId: UUID) async {
        guard incoming?.id != roomId, let me = try? API.me(),
              let p = try? await API.roomPayload(roomId), p.room.lobbyOpen,
              p.players.first(where: { $0.userId == me })?.status == "invited" else { return }
        host = try? await API.profile(p.room.hostId)
        playerCount = p.players.count
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { incoming = p.room }
        SoundCenter.shared.play(.invite)
        GameFeedback.success()
        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            withAnimation { if self.incoming?.id == roomId { self.incoming = nil } }
        }
    }

    func checkPending() async {
        guard let id = try? await API.pendingRoomInvite() else { return }
        await receive(id)
    }

    func clear() {
        withAnimation { incoming = nil }
        dismissTask?.cancel()
    }
}

struct RoomInviteBanner: View {
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @State private var center = RoomInviteCenter.shared
    @State private var busy = false

    var body: some View {
        VStack {
            if let room = center.incoming {
                HStack(spacing: 12) {
                    Avatar(url: center.host?.avatarURL, name: center.host?.name ?? "?", size: 44)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "person.3.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .padding(4).background(Nova.violet, in: Circle())
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(center.host?.name ?? "Un ami").font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                        Text("vous invite : \(room.kind?.title ?? "jeu") · \(center.playerCount) joueurs")
                            .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button { Task { await respond(room, accept: false) } } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 38, height: 38).background(Nova.danger.opacity(0.85), in: Circle())
                    }
                    .accessibilityLabel("Refuser")
                    Button { Task { await respond(room, accept: true) } } label: {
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

    private func respond(_ room: GameRoom, accept: Bool) async {
        busy = true
        defer { busy = false }
        do {
            let p = try await API.roomSimple("respond", room.id, accept: accept)
            center.clear()
            if accept { router.openGame(.room(p.room.id)) }
        } catch {
            center.clear()
            toast.show(friendlyGameMessage(error), error: true)
        }
    }
}

// MARK: - Inviting several friends

struct RoomInviteSheet: View {
    let kind: GameKind
    let onCreated: (UUID) -> Void
    @State private var settings: GameSettings
    @Environment(\.dismiss) private var dismiss
    @State private var friends: [Profile] = []
    @State private var selected: [UUID] = []
    @State private var loading = true
    @State private var busy = false
    @State private var error: String?
    @State private var query = ""

    init(kind: GameKind, settings: GameSettings = .saved, onCreated: @escaping (UUID) -> Void) {
        self.kind = kind
        self.onCreated = onCreated
        _settings = State(initialValue: settings)
    }

    private var limit: Int { kind.roomMaxPlayers - 1 }
    private var shown: [Profile] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return friends }
        return friends.filter { $0.name.lowercased().contains(q) || $0.username.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Nova.bg.ignoresSafeArea()
                List {
                    Section {
                        // Cover of the invited game, as a banner above the instructions.
                        GameCoverArt(kind: kind, radius: 20)
                            .aspectRatio(16.0 / 7.0, contentMode: .fit)
                            .frame(maxWidth: 560)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(kind.title)
                            .accessibilityAddTraits(.isImage)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    }
                    Section {
                        Text(limit == 1 ? "Choisissez votre adversaire." : "Choisissez jusqu'à \(limit) amis. La partie démarre dès que tout le monde a répondu, ou quand vous la lancez.")
                            .font(.footnote).foregroundStyle(Nova.secondary)
                            .listRowBackground(Color.clear)
                    }
                    if kind.hasSettings {
                        Section("Réglages de la partie") {
                            GameSettingsForm(kind: kind, settings: $settings)
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        }
                    }
                    if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
                    if loading {
                        ProgressView().tint(Nova.cyan).frame(maxWidth: .infinity).listRowBackground(Color.clear)
                    } else if friends.isEmpty {
                        EmptyState(icon: "person.2", title: "Aucun ami pour l'instant",
                                   message: "Suivez des personnes ou écrivez-leur pour pouvoir les inviter.")
                            .listRowBackground(Color.clear)
                    }
                    ForEach(shown) { p in
                        let on = selected.contains(p.id)
                        Button { toggle(p.id) } label: {
                            HStack(spacing: 12) {
                                Avatar(url: p.avatarURL, name: p.name, size: 42)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Text("@\(p.username)").font(.caption).foregroundStyle(Nova.secondary)
                                }
                                Spacer()
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(on ? Nova.cyan : Nova.secondary)
                                    .symbolEffect(.bounce, value: on)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(on ? Nova.violet.opacity(0.18) : Color.white.opacity(0.04))
                    }
                    Color.clear.frame(height: 70).listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
                .searchable(text: $query, prompt: "Rechercher un ami")

                GradientButton(title: selected.isEmpty ? "Choisissez au moins un ami" : "Inviter \(selected.count) ami\(selected.count > 1 ? "s" : "")",
                               loading: busy, enabled: !selected.isEmpty && !busy) {
                    Task { await create() }
                }
                .padding(.horizontal, 20).padding(.bottom, 12)
            }
            .navigationTitle("\(kind.title) en ligne")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .task {
                do { friends = try await API.gameFriends() } catch { self.error = friendlyMessage(error) }
                loading = false
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private func toggle(_ id: UUID) {
        GameFeedback.tap()
        if let i = selected.firstIndex(of: id) { selected.remove(at: i); return }
        if limit == 1 { selected = [id]; return }
        guard selected.count < limit else {
            error = "\(kind.title) se joue à \(kind.roomMaxPlayers) joueurs maximum."
            GameFeedback.error()
            return
        }
        selected.append(id)
    }

    private func create() async {
        guard let key = kind.roomKey else { return }
        busy = true
        defer { busy = false }
        do {
            GameSettings.saved = settings
            let p = try await API.createRoom(game: key, invitees: selected, settings: settings.json(for: kind))
            API.notifyRoomInvite(p.room.id)
            GameFeedback.success()
            dismiss()
            onCreated(p.room.id)
        } catch {
            self.error = friendlyGameMessage(error)
            GameFeedback.error()
        }
    }
}

// MARK: - Room screen

struct RoomView: View {
    let roomId: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @State private var room: GameRoom?
    @State private var players: [RoomPlayer] = []
    @State private var profiles: [UUID: Profile] = [:]
    @State private var error: String?
    @State private var busy = false
    @State private var rolling = false
    @State private var confirmLeave = false
    @State private var quizPicks: [Int: String] = [:]
    @State private var hiddenMismatch: String?
    @State private var raceDone = false
    @State private var priv: JSONValue = .null
    @State private var editingSettings = false
    @State private var draftSettings = GameSettings()

    private var me: UUID { (try? API.me()) ?? UUID() }
    private var mySeat: Int? { players.first { $0.userId == me }?.seat }
    private var myStatus: String? { players.first { $0.userId == me }?.status }
    private var kind: GameKind? { room?.kind }
    private var st: JSONValue { room?.state ?? .null }
    private var order: [Int] { st["order"].ints }
    private var myTurn: Bool { room?.status == "active" && room?.turnSeat != nil && room?.turnSeat == mySeat && !busy }

    var body: some View {
        GameScreen(title: kind?.title ?? "NovaGames", kind: kind) {
            VStack(spacing: 12) {
                if let error { ErrorBanner(message: error).padding(.horizontal, 16) }
                if let room {
                    playerStrip(room)
                    statusLine(room)
                    switch room.status {
                    case "lobby": lobby(room)
                    case "active", "finished": board(room).id(st["round"].int ?? 1)
                    default: Spacer()
                    }
                    footer(room)
                } else if error == nil {
                    Spacer()
                    ProgressView().tint(Nova.cyan)
                    Spacer()
                }
            }
            .padding(.vertical, 10)
        }
        .navigationBarBackButtonHidden(room?.status == "active" && myStatus == "joined")
        .toolbar {
            if room?.status == "active" && myStatus == "joined" {
                ToolbarItem(placement: .topBarLeading) {
                    Button { confirmLeave = true } label: { Label("Quitter", systemImage: "chevron.left") }
                }
            }
        }
        .confirmationDialog("Quitter la partie ?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Quitter", role: .destructive) { Task { await leave() } }
            Button("Continuer à jouer", role: .cancel) {}
        } message: {
            Text(joinedCount > 2 ? "La partie continue sans vous." : "Votre adversaire remportera la partie.")
        }
        .task { await refresh() }
        .task { await listen() }
        .task { await poll() }
        .task(id: tickTarget?.key) { await runTicks() }
        .task(id: mismatchKey) {
            guard let key = mismatchKey else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { withAnimation { hiddenMismatch = key } }
        }
        .task(id: privKey) { await loadPrivate() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
        .sheet(isPresented: $editingSettings) { settingsSheet }
    }

    private var joinedCount: Int { players.filter { $0.status == "joined" }.count }

    // MARK: Players

    private func name(_ seat: Int) -> String {
        guard let p = players.first(where: { $0.seat == seat }) else { return "Joueur \(seat + 1)" }
        if p.userId == me { return "Vous" }
        return profiles[p.userId]?.name ?? "…"
    }

    private func seatColor(_ seat: Int) -> Color {
        let k = order.firstIndex(of: seat) ?? seat
        if room?.game == "ludo" {
            let colors = st["colors"].ints
            if k < colors.count { return LudoGameView.colors[colors[k]] }
        }
        return boardGamePlayerColors[min(max(k, 0), 3)]
    }

    private func seatScore(_ seat: Int) -> Int? {
        switch room?.game {
        case "memory": st["pairs"][seat: seat].int ?? 0
        case "quiz", "2048", "snake", "hangman", "petitbac", "dominoes", "crazy_eights", "novacolor": st["scores"][seat: seat].int ?? 0
        case "snakes_ladders":
            if let k = order.firstIndex(of: seat) { st["positions"].ints.indices.contains(k) ? st["positions"].ints[k] : 0 } else { nil }
        default: nil
        }
    }

    private func playerStrip(_ room: GameRoom) -> some View {
        HStack(spacing: 8) {
            ForEach(players.filter { $0.status != "declined" }, id: \.seat) { p in
                let active = room.status == "active" && room.turnSeat == p.seat
                let gone = p.status == "left"
                VStack(spacing: 4) {
                    Avatar(url: profiles[p.userId]?.avatarURL, name: profiles[p.userId]?.name ?? "?", size: 34)
                        .overlay(Circle().strokeBorder(seatColor(p.seat), lineWidth: 2.5))
                        .overlay(alignment: .bottomTrailing) {
                            if room.winnerSeat == p.seat {
                                Image(systemName: "crown.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.yellow)
                                    .padding(3).background(Nova.bg, in: Circle())
                            } else if p.status == "invited" {
                                Image(systemName: "hourglass").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                    .padding(3).background(Nova.blue, in: Circle())
                            }
                        }
                    Text(name(p.seat)).font(.caption2.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                    if gone {
                        Text("parti").font(.caption2).foregroundStyle(Nova.danger)
                    } else if let score = seatScore(p.seat), room.status != "lobby" {
                        Text("\(score)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(seatColor(p.seat))
                            .contentTransition(.numericText())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .glass(16, glow: active)
                .opacity(gone ? 0.45 : 1)
                .scaleEffect(active ? 1.04 : 1)
                .animation(.spring(response: 0.35, dampingFraction: 0.7), value: active)
            }
        }
        .padding(.horizontal, 14)
    }

    private func statusLine(_ room: GameRoom) -> some View {
        Text(statusText(room))
            .font(.headline).foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .contentTransition(.opacity)
            .animation(.easeOut, value: statusText(room))
    }

    private func statusText(_ room: GameRoom) -> String {
        switch room.status {
        case "lobby":
            if !room.lobbyOpen { return "Invitation expirée." }
            if myStatus == "invited" { return "\(name(0)) vous invite à jouer." }
            let pending = players.filter { $0.status == "invited" }.count
            return pending > 0 ? "En attente de \(pending) réponse\(pending > 1 ? "s" : "")…" : "Tout le monde a répondu."
        case "active":
            if myStatus == "left" { return "Vous avez quitté cette partie." }
            switch room.game {
            case "quiz": return "Question \((st["index"].int ?? 0) + 1) / \(st["total"].int ?? 10)"
            case "2048", "snake": return "Course : le meilleur score gagne"
            case "hangman":
                let cat = HangmanRules.label(st["category"].string ?? "mix")
                return "Mot \((st["round_index"].int ?? 0) + 1) / \(st["rounds"].int ?? 3) · \(cat)"
            case "petitbac":
                return "Manche \((st["round_index"].int ?? 0) + 1) / \(st["rounds"].int ?? 3) · lettre \(st["letter"].string ?? "?")"
            case "dominoes":
                if st["phase"].string == "round_end" { return "Fin de la manche" }
                guard let t = room.turnSeat else { return "" }
                return t == mySeat ? "À vous de poser" : "Au tour de \(name(t))…"
            case "crazy_eights", "novacolor":
                if st["phase"].string == "round_end" { return "Fin de la manche" }
                guard let t = room.turnSeat else { return "" }
                return "Manche \(st["hand_no"].int ?? 1) · " + (t == mySeat ? "à vous de jouer" : "au tour de \(name(t))")
            default:
                guard let t = room.turnSeat else { return "" }
                return t == mySeat ? "À vous de jouer" : "Au tour de \(name(t))…"
            }
        case "finished":
            let reason = room.endReason ?? ""
            guard let w = room.winnerSeat else { return "Égalité !" }
            let iWon = w == mySeat
            switch reason {
            case "abandon": return iWon ? "Les autres ont quitté. Victoire !" : "\(name(w)) gagne par abandon."
            case "timeout": return iWon ? "Victoire : temps de jeu dépassé chez l'adversaire." : "\(name(w)) gagne au temps."
            case "time_up": return iWon ? "Temps écoulé : meilleur score, victoire !" : "Temps écoulé : \(name(w)) gagne."
            default: return iWon ? "Victoire !" : "\(name(w)) gagne la partie."
            }
        case "canceled": return "Partie annulée par l'hôte."
        default: return "Partie terminée."
        }
    }

    // MARK: Lobby

    private func lobby(_ room: GameRoom) -> some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            // Cover banner (was: floating 96×96 symbol tile — the cover carries
            // its own slow float/particle drift, and freezes under Reduce Motion).
            if let kind {
                GameCoverArt(kind: kind, radius: 24)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .frame(maxWidth: 420)
                    .padding(.horizontal, 20)
                    .shadow(color: kind.theme.glow.opacity(0.55), radius: 18)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(kind.title)
                    .accessibilityAddTraits(.isImage)
            } else {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 44, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 96, height: 96)
                    .background(LinearGradient(colors: [Nova.violet, Nova.blue], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: Nova.violet.opacity(0.6), radius: 18)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 8) {
                ForEach(players, id: \.seat) { p in
                    HStack(spacing: 10) {
                        Circle().fill(seatColor(p.seat)).frame(width: 10, height: 10)
                        Text(p.userId == room.hostId ? "\(name(p.seat)) · hôte" : name(p.seat))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Spacer()
                        Text(lobbyLabel(p.status)).font(.caption.weight(.bold))
                            .foregroundStyle(p.status == "joined" ? Nova.cyan : p.status == "invited" ? Nova.secondary : Nova.danger)
                    }
                    .padding(.horizontal, 14).frame(height: 44)
                    .glass(14)
                }
            }
            .padding(.horizontal, 20)
            if let line = settingsLine(room) {
                Label(line, systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary)
                    .padding(.horizontal, 24).multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
        }
    }

    private func lobbyLabel(_ s: String) -> String {
        switch s {
        case "joined": "Prêt"
        case "invited": "Invité…"
        case "declined": "A refusé"
        default: "Parti"
        }
    }

    // MARK: Boards

    @ViewBuilder
    private func board(_ room: GameRoom) -> some View {
        switch room.game {
        case "ludo": ludo(room)
        case "snakes_ladders": snakesLadders(room)
        case "checkers": checkers(room)
        case "memory": memory(room)
        case "quiz": quiz(room)
        case "2048", "snake": race(room)
        case "hangman":
            HangmanRoomBoard(st: st, priv: priv, mySeat: mySeat, busy: busy, name: name, color: seatColor,
                             send: { await play($0) })
        case "petitbac":
            PetitBacRoomBoard(st: st, mySeat: mySeat, busy: busy, name: name, color: seatColor,
                              send: { await play($0) })
        case "dominoes":
            DominoesRoomBoard(st: st, priv: priv, mySeat: mySeat, busy: busy, name: name, color: seatColor,
                              send: { await play($0) })
        case "crazy_eights", "novacolor":
            CardRoomBoard(game: CardGameType(rawValue: room.game) ?? .crazyEights, st: st, priv: priv, mySeat: mySeat,
                          busy: busy, name: name, color: seatColor, send: { await play($0) })
        default: Spacer()
        }
    }

    // MARK: Settings & hidden data

    private func settingsLine(_ room: GameRoom) -> String? {
        guard let kind = room.kind, kind.hasSettings else { return nil }
        var s = GameSettings()
        if let v = room.settings { s.merge(v, kind: kind) }
        return s.summary(for: kind)
    }

    private var settingsSheet: some View {
        NavigationStack {
            ScrollView {
                if let kind {
                    GameSettingsForm(kind: kind, settings: $draftSettings).padding(16)
                }
            }
            .background(Nova.bg.ignoresSafeArea())
            .navigationTitle(room?.status == "lobby" ? "Réglages de la partie" : "Réglages de la revanche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { editingSettings = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { Task { await saveSettings() } }.disabled(busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func openSettings() {
        guard let room, let kind else { return }
        var s = GameSettings.saved
        if let v = room.settings { s.merge(v, kind: kind) }
        draftSettings = s
        editingSettings = true
    }

    private func saveSettings() async {
        guard let kind else { return }
        busy = true
        defer { busy = false }
        do {
            apply(try await API.updateRoomSettings(roomId, draftSettings.json(for: kind)))
            GameSettings.saved = draftSettings
            editingSettings = false
            GameFeedback.success()
            toast.show(room?.status == "lobby" ? "Réglages enregistrés" : "Réglages appliqués à la prochaine partie")
        } catch {
            toast.show(friendlyGameMessage(error), error: true)
        }
    }

    /// Expected key of my private row for the current round, nil when the game has none.
    private var privKey: String? {
        guard let room, room.status == "active" || room.status == "finished", myStatus == "joined" else { return nil }
        let nonce = st["nonce"].string ?? ""
        switch room.game {
        case "hangman": return "\(nonce):\(st["round_index"].int ?? 0)"
        case "dominoes", "crazy_eights", "novacolor": return "\(nonce):\(st["hand_no"].int ?? 0)"
        default: return nil
        }
    }

    /// Loads my hidden data; the row is written just before the room update, so retry briefly on a stale key.
    private func loadPrivate() async {
        guard let key = privKey else { return }
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(800)) }
            guard !Task.isCancelled, privKey == key else { return }
            if let data = try? await API.roomPrivate(roomId) {
                priv = data
                if data["key"].string == key { return }
            }
        }
    }

    private func ludo(_ room: GameRoom) -> some View {
        let colors = st["colors"].ints
        let turn = st["turn"].int ?? 0
        let active = colors.indices.contains(turn) ? colors[turn] : 0
        let tokens = st["tokens"].array.map(\.ints)
        let rolled = st["rolled"].bool
        let movable = myTurn && rolled ? Set(st["movable"].ints) : []
        let msg = st["msg"].string ?? ""
        return VStack(spacing: 10) {
            LudoBoard(tokens: tokens.count == 4 ? tokens : Array(repeating: [-1, -1, -1, -1], count: 4),
                      seats: colors, activeSeat: active, movable: movable, onTap: { token in
                Task { await play(["type": "pick", "token": .number(Double(token))]) }
            })
            .aspectRatio(1, contentMode: .fit)
            .padding(.horizontal, 10)
            Text(ludoMessage(msg, rolled: rolled)).font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan).frame(height: 20)
            HStack(spacing: 20) {
                DieView(value: st["die"].int ?? 1, rolling: rolling, tint: LudoGameView.colors[active])
                GradientButton(title: rolled && myTurn ? "Touchez un pion" : "Lancer le dé",
                               loading: busy && rolling, enabled: myTurn && !rolled) {
                    Task { await roll() }
                }
            }
            .padding(.horizontal, 24)
            Spacer(minLength: 0)
        }
    }

    private func ludoMessage(_ msg: String, rolled: Bool) -> String {
        if room?.status != "active" { return "" }
        if myTurn && rolled { return "Choisissez un pion qui brille" }
        switch msg {
        case "no_move": return "Aucun pion jouable : tour suivant"
        case "capture": return "Capture ! Le pion rentre à la base"
        case "home": return "Un pion est arrivé !"
        case "six": return "6 : on rejoue"
        default: return ""
        }
    }

    private func snakesLadders(_ room: GameRoom) -> some View {
        let turn = st["turn"].int ?? 0
        let last = st["last"]
        return VStack(spacing: 12) {
            SnakesLaddersBoard(positions: st["positions"].ints).padding(.horizontal, 10)
            Text(snakesMessage(last)).font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan).frame(height: 20)
            HStack(spacing: 20) {
                DieView(value: st["die"].int ?? 1, rolling: rolling, tint: boardGamePlayerColors[min(turn, 3)])
                GradientButton(title: "Lancer le dé", loading: busy && rolling, enabled: myTurn) { Task { await roll() } }
            }
            .padding(.horizontal, 24)
            Spacer(minLength: 0)
        }
    }

    private func snakesMessage(_ last: JSONValue) -> String {
        guard !last.isNull, let idx = last["idx"].int, order.indices.contains(idx) else { return "" }
        let who = name(order[idx])
        let roll = last["roll"].int ?? 0
        switch last["via"].string {
        case "ladder": return "\(who) : \(roll), échelle jusqu'à \(last["end"].int ?? 0) !"
        case "snake": return "\(who) : \(roll), serpent… retour en \(last["end"].int ?? 0)"
        case "exact": return "\(who) : \(roll), il faut tomber pile sur 100"
        default: return "\(who) : \(roll)\(roll == 6 ? ", rejoue !" : "")"
        }
    }

    private func checkers(_ room: GameRoom) -> some View {
        let b = st["board"].ints
        let side = st["side"].int ?? 1
        let legal = myTurn && b.count == 64 ? CheckersRules.moves(b, side: side) : []
        return VStack(spacing: 12) {
            Spacer(minLength: 0)
            CheckersBoard(board: b.count == 64 ? b : CheckersRules.initial(), legal: legal, lastPath: st["last"].ints,
                          interactive: myTurn, flipped: mySeat != 0) { move in
                Task { await play(["path": .ints(move.path)]) }
            }
            .padding(.horizontal, 12)
            Text(mySeat == 0 ? "Vous jouez les pions du bas (côté hôte)" : "Vous jouez les pions du bas")
                .font(.caption).foregroundStyle(Nova.secondary)
            Spacer(minLength: 0)
        }
    }

    private var mismatchKey: String? {
        let m = st["mismatch"]
        guard !m.isNull, let a = m["a"]["i"].int, let b = m["b"]["i"].int else { return nil }
        return "\(room?.version ?? 0)-\(a)-\(b)"
    }

    private func memory(_ room: GameRoom) -> some View {
        let count = st["count"].int ?? 16
        let matched = st["matched"].object
        var faceUp: [Int: String] = [:]
        for o in st["open"].array { if let i = o["i"].int, let s = o["s"].string { faceUp[i] = s } }
        let m = st["mismatch"]
        if let key = mismatchKey, hiddenMismatch != key {
            for side in ["a", "b"] { if let i = m[side]["i"].int, let s = m[side]["s"].string { faceUp[i] = s } }
        }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
        return VStack(spacing: 12) {
            Spacer(minLength: 0)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(0..<count, id: \.self) { i in
                    let matchedSym = matched[String(i)]?.string
                    let sym = matchedSym ?? faceUp[i]
                    let card = MemoryCard(id: i, symbol: sym ?? "questionmark", color: memoryColor(sym),
                                          faceUp: sym != nil, matched: matchedSym != nil)
                    MemoryCardView(card: card)
                        .aspectRatio(0.78, contentMode: .fit)
                        .onTapGesture {
                            guard myTurn, sym == nil else { return }
                            Task { await play(["card": .number(Double(i))]) }
                        }
                }
            }
            .padding(.horizontal, 18)
            Text(myTurn ? "Retournez deux cartes" : "Mémorisez les cartes retournées…")
                .font(.footnote).foregroundStyle(Nova.secondary)
            Spacer(minLength: 0)
        }
    }

    private func memoryColor(_ symbol: String?) -> Color {
        MemoryGameView.symbols.first { $0.0 == symbol }?.1 ?? Nova.cyan
    }

    private func quiz(_ room: GameRoom) -> some View {
        let index = st["index"].int ?? 0
        let q = st["question"]
        let phase = st["phase"].string ?? "question"
        let answered = st["answered"].ints.contains(mySeat ?? -1)
        let reveal = st["reveal"]
        let correct = reveal["correct"].string
        let myPick = quizPicks[index] ?? (mySeat.flatMap { reveal["picks"][seat: $0].string })
        let deadline = parseRoomDate(phase == "reveal" ? reveal["until"].string : st["deadline"].string) ?? Date()
        return VStack(spacing: 14) {
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let left = max(0, deadline.timeIntervalSince(ctx.date))
                let total: Double = phase == "reveal" ? 3 : 15
                VStack(spacing: 6) {
                    HStack {
                        Text(q["c"].string ?? "Quiz").font(.caption.weight(.bold)).foregroundStyle(Nova.violet)
                        Spacer()
                        Text(phase == "reveal" ? "Suite dans \(Int(left.rounded(.up))) s" : "\(Int(left.rounded(.up))) s")
                            .font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(left < 5 && phase == "question" ? Nova.pink : Nova.cyan)
                    }
                    GeometryReader { g in
                        Capsule().fill(Color.white.opacity(0.08))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Nova.gradient).frame(width: g.size.width * min(1, left / total))
                            }
                    }
                    .frame(height: 6)
                }
            }
            .padding(.horizontal, 20)
            Text(q["q"].string ?? "")
                .font(.title3.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center)
                .padding(.horizontal, 20).frame(minHeight: 70)
                .id(index)
                .transition(.push(from: .trailing))
            VStack(spacing: 10) {
                ForEach(q["answers"].strings, id: \.self) { answer in
                    let isCorrect = phase == "reveal" && answer == correct
                    let isWrongPick = phase == "reveal" && answer == myPick && answer != correct
                    let picked = answer == myPick
                    let pickers = phase == "reveal" ? order.filter { reveal["picks"][seat: $0].string == answer } : []
                    Button {
                        guard phase == "question", !answered, myStatus == "joined" else { return }
                        quizPicks[index] = answer
                        Task { await play(["choice": .string(answer)]) }
                    } label: {
                        HStack {
                            Text(answer).font(.headline).foregroundStyle(.white).multilineTextAlignment(.leading)
                            Spacer()
                            HStack(spacing: -6) {
                                ForEach(pickers, id: \.self) { s in
                                    Circle().fill(seatColor(s)).frame(width: 14, height: 14)
                                        .overlay(Circle().strokeBorder(Nova.bg, lineWidth: 2))
                                }
                            }
                            if isCorrect { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                            if isWrongPick { Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.danger) }
                        }
                        .padding(.horizontal, 16).frame(minHeight: 52)
                        .background(isCorrect ? Color.green.opacity(0.22) : isWrongPick ? Nova.danger.opacity(0.22) : picked ? Nova.violet.opacity(0.3) : Color.white.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(picked ? Nova.cyan.opacity(0.8) : Color.white.opacity(0.1), lineWidth: 1))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(phase != "question" || answered)
                }
            }
            .padding(.horizontal, 18)
            Group {
                if phase == "reveal", let s = mySeat {
                    let gained = reveal["gained"][seat: s].int ?? 0
                    Text(gained > 0 ? "+\(gained) points" : "Pas de point cette fois")
                        .font(.headline).foregroundStyle(gained > 0 ? Nova.cyan : Nova.secondary)
                } else if answered {
                    Text("Réponse envoyée. En attente des autres…").font(.footnote).foregroundStyle(Nova.secondary)
                }
            }
            .frame(height: 24)
            Spacer(minLength: 0)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: index)
        .animation(.easeOut(duration: 0.25), value: phase)
    }

    @ViewBuilder
    private func race(_ room: GameRoom) -> some View {
        let endsAt = parseRoomDate(st["ends_at"].string) ?? Date()
        let iAmDone = raceDone || (mySeat.map { st["done"][seat: $0].bool } ?? false)
        VStack(spacing: 10) {
            if room.status == "active" {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, Int(endsAt.timeIntervalSince(ctx.date)))
                    HStack {
                        Label(String(format: "%d:%02d", left / 60, left % 60), systemImage: "timer")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(left < 20 ? Nova.pink : Nova.cyan)
                        Spacer()
                        let done = order.filter { st["done"][seat: $0].bool }.count
                        Text("\(done)/\(order.count) ont terminé").font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary)
                    }
                    .padding(.horizontal, 20)
                }
                if myStatus == "joined" {
                    Group {
                        if room.game == "2048" {
                            Game2048View(onReport: { score, done in report(score, done) })
                        } else {
                            SnakeGameView(difficulty: .medium, onReport: { score, done in report(score, done) })
                        }
                    }
                    .allowsHitTesting(!iAmDone)
                }
                if iAmDone {
                    Text("Vous avez terminé. Résultat quand tout le monde a fini ou à la fin du chrono.")
                        .font(.footnote).foregroundStyle(Nova.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
                }
            } else {
                raceResults(room)
            }
            Spacer(minLength: 0)
        }
    }

    private func raceResults(_ room: GameRoom) -> some View {
        let ranked = order.sorted { (st["scores"][seat: $0].int ?? 0) > (st["scores"][seat: $1].int ?? 0) }
        return VStack(spacing: 8) {
            ForEach(Array(ranked.enumerated()), id: \.element) { i, seat in
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(i == 0 ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Nova.secondary)).frame(width: 24)
                    Circle().fill(seatColor(seat)).frame(width: 10, height: 10)
                    Text(name(seat)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    Text("\(st["scores"][seat: seat].int ?? 0)").font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(Nova.cyan)
                }
                .padding(.horizontal, 14).frame(height: 48).glass(14, glow: i == 0)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    // MARK: Footer

    @ViewBuilder
    private func footer(_ room: GameRoom) -> some View {
        VStack(spacing: 10) {
            switch room.status {
            case "lobby":
                if !room.lobbyOpen {
                    Button("Menu des jeux") { router.backToGames() }.foregroundStyle(Nova.secondary)
                } else if myStatus == "invited" {
                    GradientButton(title: "Accepter", loading: busy) { Task { await simple("respond", accept: true) } }
                    Button("Refuser") { Task { await simple("respond", accept: false); dismiss() } }.foregroundStyle(Nova.secondary)
                } else if room.hostId == me {
                    GradientButton(title: joinedCount >= 2 ? "Lancer la partie (\(joinedCount) joueurs)" : "En attente d'au moins 1 ami…",
                                   loading: busy, enabled: joinedCount >= 2) { Task { await simple("start") } }
                    if room.kind?.hasSettings == true {
                        Button { openSettings() } label: { Label("Modifier les réglages", systemImage: "slider.horizontal.3") }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                    }
                    Button("Annuler la partie") { Task { await simple("leave"); dismiss() } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.danger)
                } else if myStatus == "joined" {
                    Text("Vous êtes prêt. L'hôte lance la partie.").font(.footnote).foregroundStyle(Nova.secondary)
                    Button("Quitter") { Task { await simple("leave"); dismiss() } }.foregroundStyle(Nova.secondary)
                } else {
                    Button("Menu des jeux") { router.backToGames() }.foregroundStyle(Nova.secondary)
                }
            case "active":
                if myStatus != "joined" {
                    Button("Menu des jeux") { router.backToGames() }.foregroundStyle(Nova.secondary)
                } else if room.isTurnBased, let t = room.turnSeat, t != mySeat {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let waited = ctx.date.timeIntervalSince(room.lastMove)
                        if waited > 62 {
                            Button("\(name(t)) ne joue plus : l'exclure de la partie") { Task { await simple("timeout") } }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                        } else if waited > 30 {
                            Text("\(name(t)) pourra être exclu·e dans \(max(0, 62 - Int(waited))) s s'il ne joue pas.")
                                .font(.caption).foregroundStyle(Nova.secondary)
                        }
                    }
                }
            case "finished":
                rematchPanel(room)
            default:
                Button("Menu des jeux") { router.backToGames() }.foregroundStyle(Nova.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    // MARK: Data

    private func apply(_ p: RoomPayload) {
        let old = room
        if let old, p.room.version < old.version, p.room.status == old.status { return }
        let newIds = p.players.map(\.userId).filter { profiles[$0] == nil }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            room = p.room
            players = p.players
        }
        if !newIds.isEmpty {
            Task {
                if let list = try? await API.profiles(ids: newIds) {
                    for pr in list { profiles[pr.id] = pr }
                }
            }
        }
        if let old, old.turnSeat != p.room.turnSeat, p.room.turnSeat == mySeat, p.room.status == "active" { GameFeedback.soft() }
        if old?.status == "lobby" && p.room.status == "active" { GameFeedback.success() }
        if old?.status == "finished" && p.room.status == "active" {
            // Rematch in the same room: fresh board, nothing kept from the previous round.
            quizPicks = [:]
            hiddenMismatch = nil
            raceDone = false
            priv = .null
            GameFeedback.success()
            if myStatus(in: p) == "joined" { toast.show("C'est reparti !") }
        }
        if old?.status == "active" && p.room.status == "finished" {
            if p.room.winnerSeat == mySeat {
                GameFeedback.success()
                if let kind = GameKind.fromRoom(p.room.game) { GameCenterManager.shared.reportWin(kind, online: true) }
            } else { GameFeedback.error() }
        }
        if p.room.status != "lobby" { RoomInviteCenter.shared.clear() }
    }

    private func refresh() async {
        do {
            guard let p = try await API.roomPayload(roomId) else {
                error = "Partie introuvable."
                return
            }
            apply(p)
            error = nil
        } catch {
            if room == nil { self.error = friendlyMessage(error) }
        }
    }

    private func listen() async {
        let id = roomId.uuidString.lowercased()
        let ch = Supa.base.channel("room-\(id)-\(UUID().uuidString.prefix(5))")
        let updates = ch.postgresChange(UpdateAction.self, schema: "public", table: "game_rooms", filter: "id=eq.\(id)")
        do { try await ch.subscribeWithError() } catch {
            print("[NovaMeet] room realtime failed: \(error)")
            return
        }
        for await _ in updates { await refresh() }
        await Supa.base.removeChannel(ch)
    }

    /// Safety net when realtime drops, plus presence ping every 30 s.
    private func poll() async {
        var n = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let r = room,
                  r.status == "active" || r.status == "lobby" || (r.status == "finished" && myStatus == "joined" && !rematchClosed)
            else { continue }
            await refresh()
            n += 1
            if n % 5 == 0, myStatus == "joined" { await API.pingRoom(roomId) }
        }
    }

    private var tickTarget: (key: String, at: Date)? {
        guard let room, room.status == "active" else { return nil }
        switch room.game {
        case "quiz":
            let phase = st["phase"].string ?? ""
            guard let at = parseRoomDate(phase == "reveal" ? st["reveal"]["until"].string : st["deadline"].string) else { return nil }
            return ("q\(st["index"].int ?? 0)-\(phase)", at)
        case "2048", "snake":
            guard let at = parseRoomDate(st["ends_at"].string) else { return nil }
            return ("race-\(at.timeIntervalSince1970)", at)
        case "hangman":
            let phase = st["phase"].string ?? ""
            let raw = phase == "reveal" ? st["reveal"]["until"].string : st["deadline"].string
            guard let at = parseRoomDate(raw) else { return nil }
            return ("h\(st["round_index"].int ?? 0)-\(phase)-\(raw ?? "")", at)
        case "petitbac":
            let phase = st["phase"].string ?? ""
            let raw = phase == "results" ? st["until"].string : st["deadline"].string
            guard var at = parseRoomDate(raw) else { return nil }
            if phase == "write" { at.addTimeInterval(3) }
            return ("pb\(st["round_index"].int ?? 0)-\(phase)-\(raw ?? "")", at)
        case "dominoes":
            guard st["phase"].string == "round_end", let raw = st["until"].string, let at = parseRoomDate(raw) else { return nil }
            return ("d\(st["hand_no"].int ?? 0)-\(raw)", at)
        case "crazy_eights", "novacolor":
            guard st["phase"].string == "round_end", let raw = st["until"].string, let at = parseRoomDate(raw) else { return nil }
            return ("c\(st["hand_no"].int ?? 0)-\(raw)", at)
        default: return nil
        }
    }

    /// Advances timed phases when their deadline passes (every player asks; the server applies it once).
    private func runTicks() async {
        guard let target = tickTarget else { return }
        let wait = target.at.timeIntervalSinceNow + 0.4
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        while !Task.isCancelled, tickTarget?.key == target.key {
            if let p = try? await API.roomSimple("tick", roomId) { apply(p) }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func play(_ move: JSONValue) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        GameFeedback.tap()
        do {
            apply(try await API.roomMove(roomId, move))
            if privKey != nil, let data = try? await API.roomPrivate(roomId) { priv = data }
        } catch {
            toast.show(friendlyGameMessage(error), error: true)
            await refresh()
        }
    }

    private func roll() async {
        rolling = true
        await play(["type": "roll"])
        try? await Task.sleep(for: .milliseconds(150))
        rolling = false
    }

    private func report(_ score: Int, _ done: Bool) {
        if done { raceDone = true }
        Task {
            do { apply(try await API.roomMove(roomId, ["score": .number(Double(score)), "done": .bool(done)])) } catch {
                if done { toast.show(friendlyGameMessage(error), error: true) }
            }
        }
    }

    private func simple(_ action: String, accept: Bool? = nil) async {
        busy = true
        defer { busy = false }
        do {
            apply(try await API.roomSimple(action, roomId, accept: accept))
            if action == "respond" { RoomInviteCenter.shared.clear() }
        } catch { toast.show(friendlyGameMessage(error), error: true) }
    }

    private func leave() async {
        await simple("leave")
        router.backToGames()
    }

    private func myStatus(in p: RoomPayload) -> String? { p.players.first { $0.userId == me }?.status }

    // MARK: Rematch (same room)

    private var rematch: JSONValue { st["rematch"] }
    private var rematchClosed: Bool { rematch["closed"].bool }
    private func isReady(_ seat: Int) -> Bool { rematch["votes"][seat: seat].string == "yes" }
    /// After 10 minutes without anyone asking, the server refuses a rematch.
    private func rematchExpired(_ room: GameRoom) -> Bool {
        rematch["opened_at"].isNull && Date().timeIntervalSince(room.lastMove) > 600
    }

    @ViewBuilder
    private func rematchPanel(_ room: GameRoom) -> some View {
        if myStatus != "joined" {
            Button("Menu des jeux") { router.backToGames() }.foregroundStyle(Nova.secondary)
        } else if rematchClosed || rematchExpired(room) {
            Text(rematchClosed ? "Pas assez de joueurs pour une revanche." : "La revanche n'est plus disponible.")
                .font(.footnote).foregroundStyle(Nova.secondary)
            GradientButton(title: "Menu des jeux") { Task { await leave() } }
        } else {
            let seats = players.filter { $0.status == "joined" || $0.status == "left" }.map(\.seat)
            let iAmReady = mySeat.map(isReady) ?? false
            HStack(spacing: 8) {
                ForEach(seats, id: \.self) { seat in
                    let left = players.first { $0.seat == seat }?.status == "left"
                    let ready = !left && isReady(seat)
                    HStack(spacing: 5) {
                        Image(systemName: left ? "xmark" : ready ? "checkmark.circle.fill" : "hourglass")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(left ? Nova.danger : ready ? Nova.cyan : Nova.secondary)
                            .symbolEffect(.bounce, value: ready)
                        Text(name(seat)).font(.caption2.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                    }
                    .padding(.horizontal, 10).frame(height: 30)
                    .glass(15, glow: ready)
                    .opacity(left ? 0.5 : 1)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: rematch)
            if iAmReady {
                rematchWaiting(room)
            } else {
                GradientButton(title: "Rejouer ensemble", loading: busy) {
                    GameFeedback.tap()
                    Task { await simple("rematch", accept: true) }
                }
            }
            HStack(spacing: 22) {
                if room.hostId == me, room.kind?.hasSettings == true {
                    Button { openSettings() } label: { Label("Réglages", systemImage: "slider.horizontal.3") }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                }
                Button("Quitter") { Task { await leave() } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.secondary)
            }
            if let line = settingsLine(room) {
                Text(line).font(.caption2).foregroundStyle(Nova.secondary)
            }
        }
    }

    private func rematchWaiting(_ room: GameRoom) -> some View {
        let opened = parseRoomDate(rematch["opened_at"].string) ?? Date()
        let ready = players.filter { $0.status == "joined" && isReady($0.seat) }.count
        return TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let wait = max(0, 31 - Int(ctx.date.timeIntervalSince(opened)))
            VStack(spacing: 8) {
                Text("Vous êtes prêt. La partie repart dès que tout le monde a répondu.")
                    .font(.footnote).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
                if ready >= 2 {
                    if wait == 0 {
                        GradientButton(title: "Lancer sans attendre (\(ready) joueurs)", loading: busy) {
                            Task { await simple("rematch_start") }
                        }
                    } else {
                        Text("Vous pourrez lancer sans les autres dans \(wait) s.")
                            .font(.caption.monospacedDigit()).foregroundStyle(Nova.secondary)
                    }
                }
            }
        }
    }
}
