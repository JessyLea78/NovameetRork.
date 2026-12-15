import SwiftUI

let boardGamePlayerColors: [Color] = [Nova.cyan, Nova.pink, Color(red: 1, green: 0.75, blue: 0.2), Color(red: 0.2, green: 0.95, blue: 0.6)]

struct SnakesLaddersGameView: View {
    let launch: GameLaunch

    private static let ladders = SnakesLaddersBoard.ladders
    private static let snakes = SnakesLaddersBoard.snakes

    @State private var positions: [Int] = []
    @State private var current = 0
    @State private var die = 1
    @State private var rolling = false
    @State private var busy = false
    @State private var message = ""
    @State private var winner: Int?
    @State private var epoch = 0

    private var count: Int { min(max(launch.players, 2), 4) }
    private var vsAI: Bool { launch.mode == .vsAI }
    private func isAI(_ p: Int) -> Bool { vsAI && p != 0 }
    private func name(_ p: Int) -> String { vsAI ? (p == 0 ? "Vous" : "IA \(p)") : "Joueur \(p + 1)" }

    var body: some View {
        GameScreen(title: "Serpents & Échelles", kind: .snakesLadders, onRestart: start) {
            ZStack {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        ForEach(0..<count, id: \.self) { p in
                            VStack(spacing: 2) {
                                Circle().fill(boardGamePlayerColors[p]).frame(width: 10, height: 10)
                                Text(name(p)).font(.caption2.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                                Text("\(positions.indices.contains(p) ? positions[p] : 0)").font(.caption.monospacedDigit()).foregroundStyle(Nova.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .glass(14, glow: p == current && winner == nil)
                        }
                    }
                    .padding(.horizontal, 14)
                    SnakesLaddersBoard(positions: positions).padding(.horizontal, 10)
                    Text(message).font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan).frame(height: 20)
                    HStack(spacing: 20) {
                        DieView(value: die, rolling: rolling, tint: boardGamePlayerColors[current])
                        GradientButton(title: isAI(current) ? "\(name(current)) joue…" : "Lancer le dé",
                                       enabled: !busy && !isAI(current) && winner == nil) { Task { await turn() } }
                    }
                    .padding(.horizontal, 24)
                    Spacer(minLength: 0)
                }
                .padding(.top, 10)
                if let winner {
                    GameOverCard(title: vsAI && winner == 0 ? "Victoire !" : "\(name(winner)) gagne !",
                                 subtitle: "Arrivé·e en case 100", kind: .snakesLadders, onReplay: start)
                }
            }
        }
        .onAppear { if positions.isEmpty { start() } }
        .onDisappear { epoch += 1; busy = false }
    }

    private func start() {
        epoch += 1
        positions = Array(repeating: 0, count: count)
        current = 0
        winner = nil
        busy = false
        message = vsAI ? "À vous de lancer le dé" : "Joueur 1 commence"
    }

    private func turn() async {
        guard winner == nil, !busy else { return }
        let e = epoch
        busy = true
        rolling = true
        GameFeedback.tap()
        for _ in 0..<6 {
            die = Int.random(in: 1...6)
            try? await Task.sleep(for: .milliseconds(70))
            guard e == epoch else { return }
        }
        rolling = false
        let roll = die
        let p = current
        let target = positions[p] + roll
        if target > 100 {
            message = "\(name(p)) doit faire exactement \(100 - positions[p])"
        } else {
            // Step forward cell by cell.
            for _ in 0..<roll {
                positions[p] += 1
                GameSFX.shared.play(.hop)
                try? await Task.sleep(for: .milliseconds(140))
                guard e == epoch else { return }
            }
            if let up = Self.ladders[target] {
                try? await Task.sleep(for: .milliseconds(200))
                guard e == epoch else { return }
                positions[p] = up
                message = "\(name(p)) grimpe une échelle jusqu'à \(up) !"
                GameFeedback.success()
            } else if let down = Self.snakes[target] {
                try? await Task.sleep(for: .milliseconds(200))
                guard e == epoch else { return }
                positions[p] = down
                message = "\(name(p)) glisse sur un serpent jusqu'à \(down)"
                GameFeedback.error()
            } else {
                message = "\(name(p)) avance en \(target)"
            }
        }
        if positions[p] == 100 {
            winner = p
            if vsAI, p == 0 { GameCenterManager.shared.reportWin(.snakesLadders) }
            if !vsAI || p == 0 { GameFeedback.success() }
            busy = false
            return
        }
        if roll != 6 { current = (current + 1) % count } else { message += " · Rejoue !" }
        busy = false
        if isAI(current) {
            try? await Task.sleep(for: .milliseconds(650))
            guard e == epoch else { return }
            await turn()
        }
    }
}

/// The 10×10 board with ladders, snakes and up to 4 pawns. Shared by the local and online games.
struct SnakesLaddersBoard: View {
    static let ladders: [Int: Int] = [4: 14, 9: 31, 21: 42, 28: 84, 51: 67, 72: 91, 80: 99]
    static let snakes: [Int: Int] = [17: 7, 54: 34, 62: 19, 64: 60, 87: 24, 93: 73, 95: 75, 98: 79]
    let positions: [Int]

    static func cellCenter(_ n: Int, size s: CGFloat) -> CGPoint {
        let i = n - 1
        let row = i / 10
        let col = row % 2 == 0 ? i % 10 : 9 - i % 10
        return CGPoint(x: (CGFloat(col) + 0.5) * s, y: (CGFloat(9 - row) + 0.5) * s)
    }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 10
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for n in 1...100 {
                        let c = Self.cellCenter(n, size: s)
                        let rect = CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)
                        let even = ((n - 1) / 10 + (n - 1) % 10) % 2 == 0
                        let tile = rect.insetBy(dx: 1, dy: 1)
                        ctx.fill(Path(roundedRect: tile, cornerRadius: s * 0.12),
                                 with: .linearGradient(Gradient(colors: even ? [Color.white.opacity(0.12), Color.white.opacity(0.04)]
                                                                          : [Nova.blue.opacity(0.26), Nova.blue.opacity(0.1)]),
                                                       startPoint: CGPoint(x: tile.minX, y: tile.minY), endPoint: CGPoint(x: tile.minX, y: tile.maxY)))
                        var hi = Path(); hi.move(to: CGPoint(x: tile.minX + 2, y: tile.minY + 0.6)); hi.addLine(to: CGPoint(x: tile.maxX - 2, y: tile.minY + 0.6))
                        ctx.stroke(hi, with: .color(.white.opacity(0.22)), lineWidth: 1)
                        if n == 100 {
                            ctx.fill(Path(roundedRect: tile, cornerRadius: s * 0.12), with: .color(Nova.amber.opacity(0.3)))
                        }
                        ctx.draw(Text("\(n)").font(.system(size: s * 0.24, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.5)),
                                 at: CGPoint(x: rect.minX + s * 0.24, y: rect.minY + s * 0.22))
                    }
                    for (from, to) in Self.ladders {
                        let a = Self.cellCenter(from, size: s), b = Self.cellCenter(to, size: s)
                        let dx = b.x - a.x, dy = b.y - a.y
                        let len = max(sqrt(dx * dx + dy * dy), 1)
                        let nx = -dy / len * s * 0.14, ny = dx / len * s * 0.14
                        var rails = Path()
                        rails.move(to: CGPoint(x: a.x + nx, y: a.y + ny)); rails.addLine(to: CGPoint(x: b.x + nx, y: b.y + ny))
                        rails.move(to: CGPoint(x: a.x - nx, y: a.y - ny)); rails.addLine(to: CGPoint(x: b.x - nx, y: b.y - ny))
                        var rungs = Path()
                        let steps = Int(len / (s * 0.35))
                        for k in 1..<max(steps, 2) {
                            let t = CGFloat(k) / CGFloat(max(steps, 2))
                            let px = a.x + dx * t, py = a.y + dy * t
                            rungs.move(to: CGPoint(x: px + nx, y: py + ny)); rungs.addLine(to: CGPoint(x: px - nx, y: py - ny))
                        }
                        // Drop shadow, then rungs, then raised rails with a lit edge.
                        var sh = ctx
                        sh.translateBy(x: s * 0.06, y: s * 0.1)
                        sh.addFilter(.blur(radius: 2))
                        sh.stroke(rails, with: .color(.black.opacity(0.6)), lineWidth: s * 0.1)
                        sh.stroke(rungs, with: .color(.black.opacity(0.5)), lineWidth: s * 0.06)
                        ctx.stroke(rungs, with: .color(Nova.mint.mix(with: .black, by: 0.3)), style: StrokeStyle(lineWidth: s * 0.065, lineCap: .round))
                        var g = ctx
                        g.addFilter(.shadow(color: Nova.mint.opacity(0.8), radius: 4))
                        g.stroke(rails, with: .color(Nova.mint.mix(with: .black, by: 0.2)), style: StrokeStyle(lineWidth: s * 0.1, lineCap: .round))
                        ctx.stroke(rails, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: s * 0.025, lineCap: .round))
                    }
                    for (from, to) in Self.snakes {
                        let a = Self.cellCenter(from, size: s), b = Self.cellCenter(to, size: s)
                        var path = Path()
                        path.move(to: a)
                        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                        path.addCurve(to: b, control1: CGPoint(x: mid.x + s * 1.2, y: a.y + (b.y - a.y) * 0.3),
                                      control2: CGPoint(x: mid.x - s * 1.2, y: a.y + (b.y - a.y) * 0.7))
                        let body = path.strokedPath(StrokeStyle(lineWidth: s * 0.2, lineCap: .round))
                        // Shadow on the board.
                        var sh = ctx
                        sh.translateBy(x: s * 0.06, y: s * 0.12)
                        sh.addFilter(.blur(radius: 3))
                        sh.fill(body, with: .color(.black.opacity(0.55)))
                        // Body: gradient from head to tail, dark belly line, scale pattern and a lit back.
                        var g = ctx
                        g.addFilter(.shadow(color: Nova.pink.opacity(0.7), radius: 5))
                        g.fill(body, with: .linearGradient(Gradient(colors: [Nova.pink, Nova.violet]), startPoint: a, endPoint: b))
                        ctx.stroke(path, with: .color(.black.opacity(0.28)), style: StrokeStyle(lineWidth: s * 0.06, lineCap: .round, dash: [s * 0.05, s * 0.12]))
                        var lit = ctx
                        lit.translateBy(x: -s * 0.03, y: -s * 0.04)
                        lit.stroke(path, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: s * 0.035, lineCap: .round))
                        // Tail tip.
                        ctx.fill(Path(ellipseIn: CGRect(x: b.x - s * 0.06, y: b.y - s * 0.06, width: s * 0.12, height: s * 0.12)), with: .color(Nova.violet))
                        // Head with eyes and tongue.
                        let head = CGRect(x: a.x - s * 0.2, y: a.y - s * 0.17, width: s * 0.4, height: s * 0.34)
                        var hg = ctx
                        hg.addFilter(.shadow(color: Nova.pink, radius: 5))
                        hg.fill(Path(ellipseIn: head), with: .radialGradient(Gradient(colors: [Nova.pink.mix(with: .white, by: 0.4), Nova.pink]),
                                                                             center: CGPoint(x: head.midX - s * 0.05, y: head.minY + s * 0.08), startRadius: 0, endRadius: s * 0.24))
                        var tongue = Path()
                        tongue.move(to: CGPoint(x: a.x, y: head.minY)); tongue.addLine(to: CGPoint(x: a.x, y: head.minY - s * 0.1))
                        tongue.move(to: CGPoint(x: a.x, y: head.minY - s * 0.1)); tongue.addLine(to: CGPoint(x: a.x - s * 0.05, y: head.minY - s * 0.15))
                        tongue.move(to: CGPoint(x: a.x, y: head.minY - s * 0.1)); tongue.addLine(to: CGPoint(x: a.x + s * 0.05, y: head.minY - s * 0.15))
                        ctx.stroke(tongue, with: .color(Nova.danger), style: StrokeStyle(lineWidth: max(1, s * 0.025), lineCap: .round))
                        for side: CGFloat in [-1, 1] {
                            let eye = CGRect(x: a.x + side * s * 0.08 - s * 0.045, y: a.y - s * 0.07, width: s * 0.09, height: s * 0.09)
                            ctx.fill(Path(ellipseIn: eye), with: .color(.white))
                            ctx.fill(Path(ellipseIn: eye.insetBy(dx: s * 0.022, dy: s * 0.012)), with: .color(Nova.bg))
                        }
                    }
                }
                ForEach(positions.indices, id: \.self) { p in
                    if p < positions.count {
                        let pos = positions[p]
                        let c = pos == 0 ? CGPoint(x: -s * 0.1, y: geo.size.width - s * 0.5) : Self.cellCenter(pos, size: s)
                        let off = CGPoint(x: CGFloat(p % 2) * s * 0.3 - s * 0.15, y: CGFloat(p / 2) * s * 0.3 - s * 0.15)
                        PawnPiece(color: boardGamePlayerColors[p], size: s * 0.6)
                            .hop(on: pos, height: s * 0.6)
                            .position(x: c.x + off.x, y: c.y + off.y - s * 0.12)
                            .opacity(pos == 0 ? 0.6 : 1)
                            .zIndex(Double(c.y))
                    }
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.78), value: positions)
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(6)
        .themedBoard(.snakesLadders, radius: 18, depth: 8)
    }

}
