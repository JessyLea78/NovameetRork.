import SwiftUI

nonisolated enum TicTacToeAI {
    static let lines = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]]

    static func winner(_ b: [Int]) -> Int {
        guard b.count == 9 else { return 0 }
        for l in lines where b[l[0]] != 0 && b[l[0]] == b[l[1]] && b[l[1]] == b[l[2]] { return b[l[0]] }
        return 0
    }

    static func winningLine(_ b: [Int]) -> [Int]? {
        guard b.count == 9 else { return nil }
        return lines.first { b[$0[0]] != 0 && b[$0[0]] == b[$0[1]] && b[$0[1]] == b[$0[2]] }
    }

    static func move(_ b: [Int], me: Int, difficulty: GameDifficulty) -> Int? {
        let free = b.indices.filter { b[$0] == 0 }
        guard !free.isEmpty else { return nil }
        let other = me == 1 ? 2 : 1
        switch difficulty {
        case .easy:
            if Double.random(in: 0...1) < 0.3, let w = finishing(b, me) { return w }
            return free.randomElement()
        case .medium:
            if let w = finishing(b, me) { return w }
            if let blk = finishing(b, other) { return blk }
            if Double.random(in: 0...1) < 0.25 { return best(b, me: me) }
            return b[4] == 0 ? 4 : free.randomElement()
        case .hard:
            return best(b, me: me)
        }
    }

    private static func finishing(_ b: [Int], _ who: Int) -> Int? {
        for i in b.indices where b[i] == 0 {
            var c = b; c[i] = who
            if winner(c) == who { return i }
        }
        return nil
    }

    private static func best(_ b: [Int], me: Int) -> Int? {
        var bestScore = Int.min, bestMove: Int?
        for i in b.indices.shuffled() where b[i] == 0 {
            var c = b; c[i] = me
            let s = minimax(c, turn: me == 1 ? 2 : 1, me: me, depth: 1)
            if s > bestScore { bestScore = s; bestMove = i }
        }
        return bestMove
    }

    private static func minimax(_ b: [Int], turn: Int, me: Int, depth: Int) -> Int {
        let w = winner(b)
        if w == me { return 10 - depth }
        if w != 0 { return depth - 10 }
        if !b.contains(0) { return 0 }
        var scores: [Int] = []
        for i in b.indices where b[i] == 0 {
            var c = b; c[i] = turn
            scores.append(minimax(c, turn: turn == 1 ? 2 : 1, me: me, depth: depth + 1))
        }
        return turn == me ? scores.max()! : scores.min()!
    }
}

/// 3×3 board with neon X (1) and O (2). Shared by local and online play.
struct TicTacToeBoard: View {
    let board: [Int]
    var winning: [Int]?
    var enabled: Bool
    let onTap: (Int) -> Void

    private let gap: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let cell = (geo.size.width - gap * 2) / 3
            ZStack(alignment: .topLeading) {
                ForEach(0..<9, id: \.self) { i in
                    let v = board.indices.contains(i) ? board[i] : 0
                    let win = winning?.contains(i) == true
                    Button {
                        onTap(i)
                    } label: {
                        ZStack {
                            if v != 0 {
                                TicTacToeMark(player: v, win: win)
                                    .padding(cell * 0.2)
                                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                            }
                        }
                        .frame(width: cell, height: cell)
                        .bevelTile(radius: 20,
                                   colors: win ? [Nova.violet.opacity(0.55), Nova.blue.opacity(0.35)]
                                               : [Color(red: 0.11, green: 0.14, blue: 0.27), Color(red: 0.06, green: 0.08, blue: 0.16)],
                                   depth: 4, glow: win ? Nova.violet : nil)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!enabled || v != 0)
                    .offset(x: CGFloat(i % 3) * (cell + gap), y: CGFloat(i / 3) * (cell + gap))
                    .accessibilityLabel("Case \(i + 1) \(label(v))")
                }
                if let w = winning, w.count == 3 {
                    WinStrike(from: center(w[0], cell), to: center(w[2], cell), color: TicTacToeBoard.color(board.indices.contains(w[0]) ? board[w[0]] : 1))
                        .allowsHitTesting(false)
                        .id(w)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(12)
        .themedBoard(.tictactoe, radius: 28)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: board)
    }

    static func color(_ v: Int) -> Color { v == 2 ? Nova.pink : Nova.cyan }

    private func center(_ i: Int, _ cell: CGFloat) -> CGPoint {
        CGPoint(x: CGFloat(i % 3) * (cell + gap) + cell / 2, y: CGFloat(i / 3) * (cell + gap) + cell / 2)
    }

    private func label(_ v: Int) -> String { v == 1 ? "croix" : v == 2 ? "rond" : "vide" }
}

/// Neon X or O drawn stroke by stroke when it appears.
private struct TicTacToeMark: View {
    let player: Int
    var win: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        let color = TicTacToeBoard.color(player)
        GeometryReader { g in
            let lw = g.size.width * 0.17
            ZStack {
                shape.trim(from: 0, to: progress)
                    .stroke(color.mix(with: .black, by: 0.6), style: StrokeStyle(lineWidth: lw, lineCap: .round))
                    .offset(y: lw * 0.28)
                shape.trim(from: 0, to: progress)
                    .stroke(LinearGradient(colors: [color.mix(with: .white, by: 0.45), color], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: lw, lineCap: .round))
                shape.trim(from: 0, to: progress)
                    .stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: lw * 0.22, lineCap: .round))
                    .offset(x: -lw * 0.12, y: -lw * 0.14)
                    .blendMode(.screen)
            }
            .shadow(color: color.opacity(win ? 1 : 0.75), radius: win ? 16 : 9)
        }
        .winPulse(win, color: color)
        .onAppear { if reduceMotion { progress = 1 } else { withAnimation(.easeOut(duration: 0.32)) { progress = 1 } } }
    }

    private var shape: AnyShape { player == 1 ? AnyShape(XShape()) : AnyShape(Circle().inset(by: 2)) }
}

private struct XShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        return p
    }
}

/// Glowing line drawn across the winning row.
private struct WinStrike: View {
    let from: CGPoint
    let to: CGPoint
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        let dx = to.x - from.x, dy = to.y - from.y
        let a = CGPoint(x: from.x - dx * 0.18, y: from.y - dy * 0.18)
        let b = CGPoint(x: to.x + dx * 0.18, y: to.y + dy * 0.18)
        Path { p in p.move(to: a); p.addLine(to: b) }
            .trim(from: 0, to: progress)
            .stroke(Color.white, style: StrokeStyle(lineWidth: 7, lineCap: .round))
            .shadow(color: color, radius: 8)
            .shadow(color: color, radius: 16)
            .onAppear { if reduceMotion { progress = 1 } else { withAnimation(.easeInOut(duration: 0.45).delay(0.25)) { progress = 1 } } }
    }
}

struct TicTacToeGameView: View {
    let launch: GameLaunch
    @State private var board = Array(repeating: 0, count: 9)
    @State private var turn = 1
    @State private var scores = [0, 0, 0] // draws, X, O
    @State private var finished = false
    @State private var thinking = false
    @State private var starter = 1

    private var vsAI: Bool { launch.mode == .vsAI }

    var body: some View {
        GameScreen(title: "Morpion", kind: .tictactoe, onRestart: reset) {
            VStack(spacing: 22) {
                HStack(spacing: 10) {
                    ScorePill(label: vsAI ? "Vous" : "Joueur ✕", value: "\(scores[1])", highlight: turn == 1 && !finished)
                    ScorePill(label: "Nuls", value: "\(scores[0])")
                    ScorePill(label: vsAI ? "IA" : "Joueur ◯", value: "\(scores[2])", highlight: turn == 2 && !finished)
                }
                Text(status).font(.headline).foregroundStyle(.white).animation(.easeOut, value: status)
                Spacer(minLength: 0)
                TicTacToeBoard(board: board, winning: TicTacToeAI.winningLine(board),
                               enabled: !finished && !thinking && (!vsAI || turn == 1)) { play($0) }
                    .padding(.horizontal, 28)
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: board)
                Spacer(minLength: 0)
                if finished {
                    let w = TicTacToeAI.winner(board)
                    GameOverCard(title: w == 1 ? (vsAI ? "Victoire !" : "Joueur ✕ gagne !") : w == 2 ? (vsAI ? "L'IA gagne" : "Joueur ◯ gagne !") : "Match nul",
                                 subtitle: "\(scores[1]) – \(scores[2])", kind: .tictactoe, onReplay: nextRound)
                }
            }
            .padding(.vertical, 16)
        }
    }

    private var status: String {
        let w = TicTacToeAI.winner(board)
        if w == 1 { return vsAI ? "Vous gagnez !" : "✕ gagne !" }
        if w == 2 { return vsAI ? "L'IA gagne" : "◯ gagne !" }
        if finished { return "Match nul" }
        if vsAI { return turn == 1 ? "À vous (✕)" : "L'IA réfléchit…" }
        return turn == 1 ? "Au tour de ✕" : "Au tour de ◯"
    }

    private func play(_ i: Int) {
        guard board[i] == 0, !finished else { return }
        GameFeedback.tap()
        board[i] = turn
        if checkEnd() { return }
        turn = turn == 1 ? 2 : 1
        if vsAI && turn == 2 { aiMove() }
    }

    private func aiMove() {
        thinking = true
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            if let m = TicTacToeAI.move(board, me: 2, difficulty: launch.difficulty) {
                board[m] = 2
                GameFeedback.soft()
            }
            thinking = false
            if !checkEnd() { turn = 1 }
        }
    }

    private func checkEnd() -> Bool {
        let w = TicTacToeAI.winner(board)
        if w != 0 || !board.contains(0) {
            finished = true
            scores[w] += 1
            if w == 1 || (!vsAI && w == 2) { GameFeedback.success() } else if w == 2 { GameFeedback.error() }
            if vsAI, w == 1 { GameCenterManager.shared.reportWin(.tictactoe) }
            return true
        }
        return false
    }

    private func nextRound() {
        board = Array(repeating: 0, count: 9)
        finished = false
        starter = starter == 1 ? 2 : 1
        turn = starter
        if vsAI && turn == 2 { aiMove() }
    }

    private func reset() {
        scores = [0, 0, 0]
        starter = 2
        nextRound()
    }
}
