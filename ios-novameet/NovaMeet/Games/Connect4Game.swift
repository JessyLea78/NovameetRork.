import SwiftUI

/// Connect four: 6 rows × 7 columns, index = row * 7 + col, row 0 at the top. 1 = cyan, 2 = pink.
nonisolated enum Connect4AI {
    static let rows = 6, cols = 7

    static func dropRow(_ b: [Int], col: Int) -> Int? {
        guard b.count == 42, (0..<cols).contains(col) else { return nil }
        for r in stride(from: rows - 1, through: 0, by: -1) where b[r * cols + col] == 0 { return r }
        return nil
    }

    static func validCols(_ b: [Int]) -> [Int] { (0..<cols).filter { dropRow(b, col: $0) != nil } }

    /// Cells forming a line of 4 (empty if none).
    static func winningCells(_ b: [Int]) -> [Int] {
        guard b.count == 42 else { return [] }
        let dirs = [(0, 1), (1, 0), (1, 1), (1, -1)]
        for r in 0..<rows {
            for c in 0..<cols {
                let v = b[r * cols + c]
                guard v != 0 else { continue }
                for (dr, dc) in dirs {
                    var cells = [r * cols + c]
                    for k in 1..<4 {
                        let rr = r + dr * k, cc = c + dc * k
                        guard (0..<rows).contains(rr), (0..<cols).contains(cc), b[rr * cols + cc] == v else { break }
                        cells.append(rr * cols + cc)
                    }
                    if cells.count == 4 { return cells }
                }
            }
        }
        return []
    }

    static func winner(_ b: [Int]) -> Int {
        guard let first = winningCells(b).first else { return 0 }
        return b[first]
    }

    static func drop(_ b: [Int], col: Int, who: Int) -> [Int]? {
        guard let r = dropRow(b, col: col) else { return nil }
        var c = b; c[r * cols + col] = who
        return c
    }

    static func move(_ b: [Int], me: Int, difficulty: GameDifficulty) -> Int? {
        let valid = validCols(b)
        guard !valid.isEmpty else { return nil }
        let other = me == 1 ? 2 : 1
        if difficulty == .easy { return valid.randomElement() }
        for c in valid { if let n = drop(b, col: c, who: me), winner(n) == me { return c } }
        for c in valid { if let n = drop(b, col: c, who: other), winner(n) == other { return c } }
        if difficulty == .medium {
            let safe = valid.filter { c in
                guard let n = drop(b, col: c, who: me) else { return false }
                return !validCols(n).contains { oc in drop(n, col: oc, who: other).map { winner($0) == other } ?? false }
            }
            let pool = safe.isEmpty ? valid : safe
            return pool.min { abs($0 - 3) < abs($1 - 3) || (abs($0 - 3) == abs($1 - 3) && Bool.random()) }
        }
        var best = Int.min, bestCol = valid[0]
        for c in order(valid) {
            guard let n = drop(b, col: c, who: me) else { continue }
            let s = minimax(n, depth: 4, alpha: Int.min + 1, beta: Int.max, maximizing: false, me: me)
            if s > best { best = s; bestCol = c }
        }
        return bestCol
    }

    private static func order(_ cols: [Int]) -> [Int] { cols.sorted { abs($0 - 3) < abs($1 - 3) } }

    private static func minimax(_ b: [Int], depth: Int, alpha: Int, beta: Int, maximizing: Bool, me: Int) -> Int {
        let w = winner(b)
        if w == me { return 100_000 + depth }
        if w != 0 { return -100_000 - depth }
        let valid = validCols(b)
        if depth == 0 || valid.isEmpty { return evaluate(b, me: me) }
        var a = alpha, bt = beta
        let who = maximizing ? me : (me == 1 ? 2 : 1)
        if maximizing {
            var v = Int.min
            for c in order(valid) {
                guard let n = drop(b, col: c, who: who) else { continue }
                v = max(v, minimax(n, depth: depth - 1, alpha: a, beta: bt, maximizing: false, me: me))
                a = max(a, v)
                if a >= bt { break }
            }
            return v
        } else {
            var v = Int.max
            for c in order(valid) {
                guard let n = drop(b, col: c, who: who) else { continue }
                v = min(v, minimax(n, depth: depth - 1, alpha: a, beta: bt, maximizing: true, me: me))
                bt = min(bt, v)
                if a >= bt { break }
            }
            return v
        }
    }

    private static func evaluate(_ b: [Int], me: Int) -> Int {
        let other = me == 1 ? 2 : 1
        var score = 0
        for r in 0..<rows where b[r * cols + 3] == me { score += 3 }
        func window(_ cells: [Int]) {
            let vals = cells.map { b[$0] }
            let m = vals.filter { $0 == me }.count, o = vals.filter { $0 == other }.count, e = vals.filter { $0 == 0 }.count
            if m == 3 && e == 1 { score += 5 } else if m == 2 && e == 2 { score += 2 }
            if o == 3 && e == 1 { score -= 4 }
        }
        for r in 0..<rows {
            for c in 0..<cols {
                if c + 3 < cols { window((0..<4).map { r * cols + c + $0 }) }
                if r + 3 < rows { window((0..<4).map { (r + $0) * cols + c }) }
                if r + 3 < rows && c + 3 < cols { window((0..<4).map { (r + $0) * cols + c + $0 }) }
                if r + 3 < rows && c - 3 >= 0 { window((0..<4).map { (r + $0) * cols + c - $0 }) }
            }
        }
        return score
    }
}

struct Connect4Board: View {
    let board: [Int]
    var last: Int?
    var winning: [Int]
    var enabled: Bool
    let onColumn: (Int) -> Void

    private let pad: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let cell = (geo.size.width - pad * 2) / 7
            ZStack(alignment: .topLeading) {
                // Back panel seen through the holes.
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.08), Color(red: 0.05, green: 0.07, blue: 0.16)],
                                         startPoint: .top, endPoint: .bottom))
                // Tokens sit between the back panel and the pierced front frame.
                ForEach(0..<42, id: \.self) { i in
                    let v = board.indices.contains(i) ? board[i] : 0
                    if v != 0 {
                        let r = i / 7, c = i % 7
                        Token25D(color: v == 1 ? Nova.cyan : Nova.pink, size: cell * 0.8,
                                 highlight: winning.contains(i) || last == i, rings: true)
                            .winPulse(winning.contains(i), color: v == 1 ? Nova.cyan : Nova.pink)
                            .frame(width: cell, height: cell)
                            .offset(x: pad + CGFloat(c) * cell, y: pad + CGFloat(r) * cell)
                            .transition(.dropIn(pad + CGFloat(r + 1) * cell))
                    }
                }
                Connect4Frame(cell: cell, pad: pad)
                    .allowsHitTesting(false)
                // Invisible column buttons on top, with a glow while pressed.
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { c in
                        Button {
                            onColumn(c)
                        } label: {
                            Color.clear.frame(width: cell).frame(maxHeight: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(ColumnGlowStyle())
                        .disabled(!enabled || Connect4AI.dropRow(board, col: c) == nil)
                        .accessibilityLabel("Colonne \(c + 1)")
                    }
                }
                .padding(.horizontal, pad)
            }
            .animation(.interpolatingSpring(stiffness: 190, damping: 13), value: board)
        }
        .aspectRatio(7.0 / 6.0 * 0.97, contentMode: .fit)
        .themedBoard(.connect4, radius: 22, depth: 9)
    }
}

/// Front frame of the Connect 4 grid: a lacquered blue panel pierced with bevelled holes.
private struct Connect4Frame: View {
    let cell: CGFloat
    let pad: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let holeR = cell * 0.42
            var panel = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 22, style: .continuous)
            var holes = Path()
            for r in 0..<6 {
                for c in 0..<7 {
                    let cx = pad + (CGFloat(c) + 0.5) * cell, cy = pad + (CGFloat(r) + 0.5) * cell
                    holes.addEllipse(in: CGRect(x: cx - holeR, y: cy - holeR, width: holeR * 2, height: holeR * 2))
                }
            }
            panel.addPath(holes)
            ctx.fill(panel, with: .linearGradient(Gradient(colors: [Color(red: 0.16, green: 0.36, blue: 0.95), Color(red: 0.12, green: 0.18, blue: 0.62), Color(red: 0.2, green: 0.1, blue: 0.5)]),
                                                  startPoint: .zero, endPoint: CGPoint(x: size.width * 0.4, y: size.height)),
                     style: FillStyle(eoFill: true))
            // Bevel on every hole: shade on top, light at the bottom (looking into a cavity).
            for r in 0..<6 {
                for c in 0..<7 {
                    let cx = pad + (CGFloat(c) + 0.5) * cell, cy = pad + (CGFloat(r) + 0.5) * cell
                    let rect = CGRect(x: cx - holeR, y: cy - holeR, width: holeR * 2, height: holeR * 2)
                    ctx.stroke(Path(ellipseIn: rect), with: .linearGradient(Gradient(colors: [.black.opacity(0.6), .white.opacity(0.45)]),
                                                                             startPoint: CGPoint(x: cx, y: rect.minY), endPoint: CGPoint(x: cx, y: rect.maxY)),
                               lineWidth: max(1.5, cell * 0.05))
                }
            }
            // Gloss across the top of the frame.
            var gloss = Path(roundedRect: CGRect(x: 0, y: 0, width: size.width, height: pad + cell * 0.08), cornerRadius: 22)
            gloss.addRect(.zero)
            ctx.fill(gloss, with: .linearGradient(Gradient(colors: [.white.opacity(0.3), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: pad + cell * 0.08)))
        }
        .overlay(GameGrain(opacity: 0.05).mask(Connect4Mask(cell: cell, pad: pad)))
        .drawingGroup()
    }
}

private struct Connect4Mask: Shape {
    let cell: CGFloat
    let pad: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        for r in 0..<6 {
            for c in 0..<7 {
                let cx = pad + (CGFloat(c) + 0.5) * cell, cy = pad + (CGFloat(r) + 0.5) * cell, hr = cell * 0.42
                p.addEllipse(in: CGRect(x: cx - hr, y: cy - hr, width: hr * 2, height: hr * 2))
            }
        }
        return p.normalized(eoFill: true)
    }
}

/// Column highlight while a finger is on it.
private struct ColumnGlowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.25), Nova.cyan.opacity(0.12), .clear], startPoint: .top, endPoint: .bottom))
                    .opacity(configuration.isPressed ? 1 : 0)
                    .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            }
    }
}

struct Connect4GameView: View {
    let launch: GameLaunch
    @State private var board = Array(repeating: 0, count: 42)
    @State private var last: Int?
    @State private var turn = 1
    @State private var starter = 1
    @State private var finished = false
    @State private var thinking = false
    @State private var epoch = 0
    @State private var scores = [0, 0, 0]

    private var vsAI: Bool { launch.mode == .vsAI }

    var body: some View {
        GameScreen(title: "Puissance 4", kind: .connect4, onRestart: reset) {
            VStack(spacing: 20) {
                HStack(spacing: 10) {
                    ScorePill(label: vsAI ? "Vous" : "Cyan", value: "\(scores[1])", highlight: turn == 1 && !finished)
                    ScorePill(label: "Nuls", value: "\(scores[0])")
                    ScorePill(label: vsAI ? "IA" : "Rose", value: "\(scores[2])", highlight: turn == 2 && !finished)
                }
                Text(status).font(.headline).foregroundStyle(.white)
                Spacer(minLength: 0)
                Connect4Board(board: board, last: last, winning: Connect4AI.winningCells(board),
                              enabled: !finished && !thinking && (!vsAI || turn == 1)) { play($0) }
                    .padding(.horizontal, 12)
                Spacer(minLength: 0)
                if finished {
                    let w = Connect4AI.winner(board)
                    GameOverCard(title: w == 1 ? (vsAI ? "Victoire !" : "Cyan gagne !") : w == 2 ? (vsAI ? "L'IA gagne" : "Rose gagne !") : "Match nul",
                                 subtitle: "\(scores[1]) – \(scores[2])", kind: .connect4, onReplay: nextRound)
                }
            }
            .padding(.vertical, 16)
        }
    }

    private var status: String {
        let w = Connect4AI.winner(board)
        if w == 1 { return vsAI ? "Vous gagnez !" : "Cyan gagne !" }
        if w == 2 { return vsAI ? "L'IA gagne" : "Rose gagne !" }
        if finished { return "Match nul" }
        if vsAI { return turn == 1 ? "À vous de jouer" : "L'IA réfléchit…" }
        return turn == 1 ? "Au tour de Cyan" : "Au tour de Rose"
    }

    private func play(_ col: Int) {
        guard !finished, let r = Connect4AI.dropRow(board, col: col) else { return }
        GameFeedback.drop()
        board[r * 7 + col] = turn
        last = r * 7 + col
        if checkEnd() { return }
        turn = turn == 1 ? 2 : 1
        if vsAI && turn == 2 { aiMove() }
    }

    private func aiMove() {
        thinking = true
        let snapshot = board, difficulty = launch.difficulty, e = epoch
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard e == epoch else { return }
            let col = await Task.detached(priority: .userInitiated) {
                Connect4AI.move(snapshot, me: 2, difficulty: difficulty)
            }.value
            guard e == epoch else { return }
            if let col, let r = Connect4AI.dropRow(board, col: col) {
                board[r * 7 + col] = 2
                last = r * 7 + col
                GameFeedback.drop()
            }
            thinking = false
            if !checkEnd() { turn = 1 }
        }
    }

    private func checkEnd() -> Bool {
        let w = Connect4AI.winner(board)
        if w != 0 || !board.contains(0) {
            finished = true
            scores[w] += 1
            if w == 1 || (!vsAI && w == 2) { GameFeedback.success() } else if w == 2 { GameFeedback.error() }
            if vsAI, w == 1 { GameCenterManager.shared.reportWin(.connect4) }
            return true
        }
        return false
    }

    private func nextRound() {
        board = Array(repeating: 0, count: 42)
        last = nil
        finished = false
        starter = starter == 1 ? 2 : 1
        turn = starter
        if vsAI && turn == 2 { aiMove() }
    }

    private func reset() {
        epoch += 1
        scores = [0, 0, 0]
        starter = 2
        nextRound()
    }
}
