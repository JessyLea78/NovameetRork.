import SwiftUI

/// 8×8 draughts. Board values: 1 / 2 = bottom side man / king (moves up), -1 / -2 = top side.
/// Captures are mandatory (men capture backwards too), multi-jumps continue, kings fly.
nonisolated enum CheckersRules {
    struct Move: Hashable, Sendable {
        let path: [Int]      // squares visited, first is the start
        let captured: [Int]
        var from: Int { path[0] }
        var to: Int { path[path.count - 1] }
    }

    static let dirs = [(-1, -1), (-1, 1), (1, -1), (1, 1)]

    static func initial() -> [Int] {
        var b = Array(repeating: 0, count: 64)
        for r in 0..<8 {
            for c in 0..<8 where (r + c) % 2 == 1 {
                if r < 3 { b[r * 8 + c] = -1 } else if r > 4 { b[r * 8 + c] = 1 }
            }
        }
        return b
    }

    static func side(_ v: Int) -> Int { v > 0 ? 1 : v < 0 ? -1 : 0 }
    static func inside(_ r: Int, _ c: Int) -> Bool { (0..<8).contains(r) && (0..<8).contains(c) }

    static func moves(_ b: [Int], side s: Int) -> [Move] {
        var caps: [Move] = []
        for i in 0..<64 where side(b[i]) == s { captures(b, from: i, piece: b[i], path: [i], taken: [], out: &caps) }
        if !caps.isEmpty { return caps }
        var out: [Move] = []
        for i in 0..<64 where side(b[i]) == s {
            let r = i / 8, c = i % 8
            let king = abs(b[i]) == 2
            for (dr, dc) in dirs {
                if !king && dr != -s { continue }
                var k = 1
                while inside(r + dr * k, c + dc * k), b[(r + dr * k) * 8 + c + dc * k] == 0 {
                    out.append(Move(path: [i, (r + dr * k) * 8 + c + dc * k], captured: []))
                    if !king { break }
                    k += 1
                }
            }
        }
        return out
    }

    private static func captures(_ b: [Int], from i: Int, piece: Int, path: [Int], taken: [Int], out: inout [Move]) {
        let r = i / 8, c = i % 8
        let s = side(piece)
        let king = abs(piece) == 2
        var found = false
        for (dr, dc) in dirs {
            var k = 1
            // Kings slide over empty squares first.
            if king {
                while inside(r + dr * k, c + dc * k), b[(r + dr * k) * 8 + c + dc * k] == 0 { k += 1 }
            }
            let er = r + dr * k, ec = c + dc * k
            guard inside(er, ec) else { continue }
            let e = er * 8 + ec
            guard side(b[e]) == -s, !taken.contains(e) else { continue }
            var l = 1
            while inside(er + dr * l, ec + dc * l), b[(er + dr * l) * 8 + ec + dc * l] == 0 {
                let land = (er + dr * l) * 8 + ec + dc * l
                found = true
                var nb = b
                nb[land] = piece
                nb[i] = 0
                captures(nb, from: land, piece: piece, path: path + [land], taken: taken + [e], out: &out)
                if !king { break }
                l += 1
            }
        }
        if !found && path.count > 1 { out.append(Move(path: path, captured: taken)) }
    }

    static func apply(_ b: [Int], _ m: Move) -> [Int] {
        var nb = b
        let piece = nb[m.from]
        nb[m.from] = 0
        for x in m.captured { nb[x] = 0 }
        var p = piece
        let row = m.to / 8
        if piece == 1 && row == 0 { p = 2 }
        if piece == -1 && row == 7 { p = -2 }
        nb[m.to] = p
        return nb
    }

    static func evaluate(_ b: [Int], for s: Int) -> Int {
        var v = 0
        for i in 0..<64 where b[i] != 0 {
            let r = i / 8
            let piece = b[i]
            var val = abs(piece) == 2 ? 320 : 100
            if abs(piece) == 1 { val += piece > 0 ? (7 - r) * 4 : r * 4 }
            let c = i % 8
            if (2...5).contains(c) && (2...5).contains(r) { val += 6 }
            v += side(piece) == s ? val : -val
        }
        return v
    }

    static func bestMove(_ b: [Int], side s: Int, difficulty: GameDifficulty) -> Move? {
        let all = moves(b, side: s)
        guard !all.isEmpty else { return nil }
        if difficulty == .easy && Double.random(in: 0...1) < 0.5 { return all.randomElement() }
        let depth = difficulty == .easy ? 1 : difficulty == .medium ? 3 : 5
        var best = Int.min, choice = all[0]
        for m in all.shuffled() {
            let v = -negamax(apply(b, m), depth: depth - 1, alpha: Int.min + 1, beta: Int.max - 1, side: -s)
            if v > best { best = v; choice = m }
        }
        return choice
    }

    private static func negamax(_ b: [Int], depth: Int, alpha: Int, beta: Int, side s: Int) -> Int {
        let all = moves(b, side: s)
        if all.isEmpty { return -100_000 - depth }
        if depth <= 0 { return evaluate(b, for: s) }
        var a = alpha
        var best = Int.min + 1
        for m in all {
            let v = -negamax(apply(b, m), depth: depth - 1, alpha: -beta, beta: -a, side: -s)
            best = max(best, v)
            a = max(a, v)
            if a >= beta { break }
        }
        return best
    }
}

struct CheckersGameView: View {
    let launch: GameLaunch
    @State private var board = CheckersRules.initial()
    @State private var turn = 1
    @State private var legal: [CheckersRules.Move] = []
    @State private var lastMove: CheckersRules.Move?
    @State private var thinking = false
    @State private var animating = false
    @State private var quietPlies = 0
    @State private var result: String?
    @State private var epoch = 0

    private var vsAI: Bool { launch.mode == .vsAI }
    private var count: (Int, Int) {
        (board.filter { $0 > 0 }.count, board.filter { $0 < 0 }.count)
    }

    var body: some View {
        GameScreen(title: "Dames", kind: .checkers, onRestart: start) {
            ZStack {
                VStack(spacing: 16) {
                    HStack(spacing: 10) {
                        ScorePill(label: vsAI ? "Vous" : "Cyan", value: "\(count.0)", highlight: turn == 1 && result == nil)
                        ScorePill(label: vsAI ? "IA" : "Rose", value: "\(count.1)", highlight: turn == -1 && result == nil)
                    }
                    Text(status).font(.headline).foregroundStyle(.white)
                    CheckersBoard(board: board, legal: legal, lastPath: lastMove?.path ?? [],
                                  interactive: result == nil && !thinking && !animating && !(vsAI && turn == -1)) { m in
                        Task { await perform(m) }
                    }
                    .padding(.horizontal, 10)
                    if legal.contains(where: { !$0.captured.isEmpty }) && result == nil && !(vsAI && turn == -1) {
                        InfoBanner(message: "Prise obligatoire", icon: "exclamationmark.circle").padding(.horizontal, 20)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
                if let result {
                    GameOverCard(title: result, kind: .checkers, onReplay: start)
                }
            }
        }
        .onAppear { if legal.isEmpty && result == nil { refreshLegal() } }
        .onDisappear { epoch += 1 }
    }

    private var status: String {
        if result != nil { return "Partie terminée" }
        if vsAI { return turn == 1 ? "À vous de jouer" : "L'IA réfléchit…" }
        return turn == 1 ? "Au tour de Cyan" : "Au tour de Rose"
    }

    private func start() {
        epoch += 1
        board = CheckersRules.initial()
        turn = 1
        lastMove = nil
        thinking = false
        animating = false
        quietPlies = 0
        result = nil
        refreshLegal()
    }

    private func refreshLegal() { legal = CheckersRules.moves(board, side: turn) }

    private func perform(_ m: CheckersRules.Move) async {
        let e = epoch
        animating = true
        let piece = board[m.from]
        var current = m.from
        // Animate hop by hop.
        for (k, step) in m.path.dropFirst().enumerated() {
            board[current] = 0
            board[step] = piece
            if k < m.captured.count { board[m.captured[k]] = 0; GameFeedback.capture() }
            current = step
            if m.path.count > 2 {
                try? await Task.sleep(for: .milliseconds(220))
                guard e == epoch else { return }
            }
        }
        board = CheckersRules.apply(boardBefore(m, piece: piece), m)
        lastMove = m
        GameFeedback.tap()
        quietPlies = (!m.captured.isEmpty || abs(piece) == 1) ? 0 : quietPlies + 1
        turn = -turn
        refreshLegal()
        animating = false
        if legal.isEmpty {
            let winnerIsBottom = turn == -1
            if vsAI { result = winnerIsBottom ? "Victoire !" : "L'IA gagne" } else { result = winnerIsBottom ? "Cyan gagne !" : "Rose gagne !" }
            if winnerIsBottom || !vsAI { GameFeedback.success() } else { GameFeedback.error() }
            if vsAI, winnerIsBottom { GameCenterManager.shared.reportWin(.checkers) }
            return
        }
        if quietPlies >= 50 {
            result = "Match nul"
            return
        }
        if vsAI && turn == -1 { await aiTurn() }
    }

    /// Rebuilds the board as it was before `m` so `apply` handles promotion consistently.
    private func boardBefore(_ m: CheckersRules.Move, piece: Int) -> [Int] {
        var b = board
        b[m.to] = 0
        b[m.from] = piece
        return b
    }

    private func aiTurn() async {
        let e = epoch
        thinking = true
        let snapshot = board, difficulty = launch.difficulty
        try? await Task.sleep(for: .milliseconds(350))
        let move = await Task.detached(priority: .userInitiated) {
            CheckersRules.bestMove(snapshot, side: -1, difficulty: difficulty)
        }.value
        guard e == epoch else { return }
        thinking = false
        if let move { await perform(move) }
    }
}

/// 8×8 draughts board with selection and move targets. `flipped` shows the top side at the bottom.
struct CheckersBoard: View {
    let board: [Int]
    let legal: [CheckersRules.Move]
    let lastPath: [Int]
    let interactive: Bool
    var flipped = false
    let onMove: (CheckersRules.Move) -> Void
    @State private var selected: Int?
    @State private var mounted = false

    private var targets: [Int: CheckersRules.Move] {
        guard let selected else { return [:] }
        var out: [Int: CheckersRules.Move] = [:]
        for m in legal where m.from == selected && out[m.to] == nil { out[m.to] = m }
        return out
    }

    var body: some View {
        let movable = Set(legal.map(\.from))
        let t = targets
        return GeometryReader { geo in
            let s = geo.size.width / 8
            ZStack(alignment: .topLeading) {
                CheckersSquares(lastPath: lastPath, flipped: flipped)
                ForEach(0..<64, id: \.self) { i in
                    let p = display(i, s)
                    ZStack {
                        if selected == i {
                            RoundedRectangle(cornerRadius: 4).strokeBorder(Nova.cyan, lineWidth: 2.5)
                                .shadow(color: Nova.cyan, radius: 6)
                        }
                        if t[i] != nil {
                            Circle().fill(RadialGradient(colors: [Nova.cyan.opacity(0.9), Nova.cyan.opacity(0.2)], center: .center, startRadius: 1, endRadius: s * 0.2))
                                .frame(width: s * 0.34, height: s * 0.34)
                                .shadow(color: Nova.cyan, radius: 6)
                                .winPulse(true, color: Nova.cyan)
                        }
                    }
                    .frame(width: s, height: s)
                    .contentShape(Rectangle())
                    .onTapGesture { if interactive { tap(i) } }
                    .offset(x: p.x, y: p.y)
                }
                ForEach(pieces, id: \.self) { i in
                    let p = display(i, s)
                    CheckersPiece(value: board[i], size: s * 0.8, highlight: interactive && movable.contains(i) && selected == nil || selected == i,
                                  route: arrivalRoute(to: i, s))
                        .frame(width: s, height: s)
                        .offset(x: p.x, y: p.y)
                        .allowsHitTesting(false)
                        .zIndex(lastPath.last == i ? 2 : 1)
                        .transition(.asymmetric(insertion: .identity, removal: .scale(scale: 0.8).combined(with: .opacity)))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(10)
        .themedBoard(.checkers, radius: 18, depth: 8)
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: board)
        .onChange(of: board) { selected = nil }
        .task { mounted = true }
    }

    private var pieces: [Int] { board.indices.filter { board[$0] != 0 } }

    private func display(_ i: Int, _ s: CGFloat) -> CGPoint {
        let d = flipped ? 63 - i : i
        return CGPoint(x: CGFloat(d % 8) * s, y: CGFloat(d / 8) * s)
    }

    /// Offsets (relative to the final cell) the piece visits when it just arrived by the last move.
    private func arrivalRoute(to i: Int, _ s: CGFloat) -> [CGSize] {
        guard mounted, lastPath.count >= 2, lastPath.last == i else { return [] }
        let end = display(i, s)
        return lastPath.dropLast().map { c in
            let p = display(c, s)
            return CGSize(width: p.x - end.x, height: p.y - end.y)
        }
    }

    private func tap(_ i: Int) {
        if let m = targets[i] {
            selected = nil
            onMove(m)
            return
        }
        let side = legal.first.map { CheckersRules.side(board[$0.from]) } ?? 0
        if side != 0 && CheckersRules.side(board[i]) == side {
            if legal.contains(where: { $0.from == i }) {
                GameFeedback.tap()
                selected = i
            } else if legal.contains(where: { !$0.captured.isEmpty }) {
                GameFeedback.error()
            }
        } else {
            selected = nil
        }
    }

}

/// Lacquered squares with grain; the last move's path glows violet.
private struct CheckersSquares: View {
    let lastPath: [Int]
    let flipped: Bool

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let s = size.width / 8
                for i in 0..<64 {
                    let d = flipped ? 63 - i : i
                    let r = CGRect(x: CGFloat(d % 8) * s, y: CGFloat(d / 8) * s, width: s, height: s)
                    let dark = (i / 8 + i % 8) % 2 == 1
                    if dark {
                        ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(red: 0.12, green: 0.15, blue: 0.32), Color(red: 0.06, green: 0.08, blue: 0.19)]),
                                                                startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)))
                        // Bevel lines.
                        var top = Path(); top.move(to: CGPoint(x: r.minX, y: r.minY + 0.5)); top.addLine(to: CGPoint(x: r.maxX, y: r.minY + 0.5))
                        ctx.stroke(top, with: .color(.white.opacity(0.1)), lineWidth: 1)
                    } else {
                        ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(red: 0.86, green: 0.83, blue: 0.95), Color(red: 0.68, green: 0.66, blue: 0.82)]),
                                                                startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)))
                    }
                    if lastPath.contains(i) {
                        ctx.fill(Path(r), with: .color(Nova.violet.opacity(0.42)))
                        ctx.stroke(Path(r.insetBy(dx: 1, dy: 1)), with: .color(Nova.violet.opacity(0.8)), lineWidth: 1)
                    }
                }
            }
            GameGrain(opacity: 0.08, density: 1.3)
        }
    }
}

/// A draughts piece; when it has just moved it glides along each hop of its route.
private struct CheckersPiece: View {
    let value: Int
    let size: CGFloat
    let highlight: Bool
    let route: [CGSize]
    @State private var offset: CGSize = .zero
    @State private var lift: CGFloat = 0

    var body: some View {
        let color = value > 0 ? Nova.cyan : Nova.pink
        Token25D(color: color, size: size, highlight: highlight, crowned: abs(value) == 2)
            .scaleEffect(1 + lift * 0.12)
            .offset(x: offset.width, y: offset.height - lift * size * 0.25)
            .pop(on: abs(value) == 2, amount: 1.25)
            .onAppear {
                guard !route.isEmpty else { return }
                offset = route[0]
                Task { @MainActor in
                    let hops = Array(route.dropFirst()) + [CGSize.zero]
                    for target in hops {
                        withAnimation(.easeInOut(duration: 0.11)) { lift = 1 }
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) { offset = target }
                        try? await Task.sleep(for: .milliseconds(120))
                        withAnimation(.easeIn(duration: 0.1)) { lift = 0 }
                        try? await Task.sleep(for: .milliseconds(110))
                    }
                }
            }
    }
}
