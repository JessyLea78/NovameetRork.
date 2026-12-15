import SwiftUI

private struct Tile: Identifiable, Equatable {
    let id = UUID()
    var value: Int
    var r: Int
    var c: Int
    var merged = false
}

struct Game2048View: View {
    /// Online race: reports (score, finished) to the room instead of showing the local end screens.
    var onReport: ((Int, Bool) -> Void)? = nil
    @State private var tiles: [Tile] = []
    @State private var lastReport = Date.distantPast
    @State private var reportedScore = -1
    @State private var score = 0
    @State private var over = false
    @State private var won = false
    @State private var keepGoing = false
    @State private var newBest = false

    var body: some View {
        if onReport != nil {
            onlineContent
        } else {
            GameScreen(title: "2048", kind: .g2048, onRestart: start) {
                ZStack {
                    VStack(spacing: 18) {
                        HStack(spacing: 10) {
                            ScorePill(label: "Score", value: "\(score)", highlight: true)
                            ScorePill(label: "Record", value: "\(max(ScoreStore.best(.g2048), score))")
                        }
                        board.padding(.horizontal, 16)
                            .gesture(DragGesture(minimumDistance: 14).onEnded { v in if let d = v.swipe { move(d) } })
                        Text("Glissez pour fusionner les tuiles identiques").font(.footnote).foregroundStyle(Nova.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 12)
                    if won && !keepGoing && !over {
                        winCard
                    }
                    if over {
                        GameOverCard(title: "Plus de coups possibles", score: score, newBest: newBest, kind: .g2048, onReplay: start)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: over)
            }
            .onAppear { if tiles.isEmpty { start() } }
        }
    }

    private var onlineContent: some View {
        VStack(spacing: 10) {
            board.padding(.horizontal, 16)
                .gesture(DragGesture(minimumDistance: 14).onEnded { v in if let d = v.swipe { move(d) } })
                .opacity(over ? 0.5 : 1)
            Text(over ? "Plus de coups : score envoyé \(score)" : "Score \(score) · glissez pour fusionner")
                .font(.footnote.weight(.semibold)).foregroundStyle(over ? Nova.cyan : Nova.secondary)
                .contentTransition(.numericText())
        }
        .onAppear { if tiles.isEmpty { start() } }
    }

    private var winCard: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("2048 !").font(.system(size: 40, weight: .heavy)).foregroundStyle(Nova.gradient)
                Text("Vous avez atteint la tuile 2048.").foregroundStyle(Nova.secondary)
                GradientButton(title: "Continuer") { keepGoing = true }
                Button("Nouvelle partie") { finish(); start() }.foregroundStyle(Nova.secondary)
            }
            .padding(24).glass(28, glow: true).padding(28)
        }
        .transition(.opacity)
    }

    private var board: some View {
        GeometryReader { geo in
            let gap: CGFloat = 8
            let s = (geo.size.width - gap * 5) / 4
            ZStack(alignment: .topLeading) {
                ForEach(0..<16, id: \.self) { i in
                    // Recessed slot.
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.35))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.black.opacity(0.6), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
                        .frame(width: s, height: s)
                        .offset(x: gap + CGFloat(i % 4) * (s + gap), y: gap + CGFloat(i / 4) * (s + gap))
                }
                ForEach(tiles) { t in
                    TileView(value: t.value, size: s)
                        .offset(x: gap + CGFloat(t.c) * (s + gap), y: gap + CGFloat(t.r) * (s + gap))
                        .zIndex(Double(t.value))
                        .transition(.asymmetric(insertion: .scale(scale: 0.2).combined(with: .opacity),
                                                removal: .opacity.animation(.easeOut(duration: 0.08).delay(0.1))))
                }
            }
            .animation(.spring(response: 0.18, dampingFraction: 0.85), value: tiles)
        }
        .aspectRatio(1, contentMode: .fit)
        .themedBoard(.g2048, radius: 20, depth: 7)
    }

    private func start() {
        tiles = []
        score = 0
        over = false
        won = false
        keepGoing = false
        newBest = false
        spawn(); spawn()
    }

    private func spawn() {
        var free: [(Int, Int)] = []
        for r in 0..<4 { for c in 0..<4 where !tiles.contains(where: { $0.r == r && $0.c == c }) { free.append((r, c)) } }
        guard let (r, c) = free.randomElement() else { return }
        tiles.append(Tile(value: Double.random(in: 0...1) < 0.9 ? 2 : 4, r: r, c: c))
    }

    private func move(_ d: SwipeDir) {
        guard !over, !(won && !keepGoing && onReport == nil) else { return }
        var next: [Tile] = []
        var gained = 0
        var moved = false
        for line in 0..<4 {
            // Cells of this line ordered from the side tiles move towards.
            let positions: [(Int, Int)] = (0..<4).map { k in
                switch d {
                case .left: (line, k)
                case .right: (line, 3 - k)
                case .up: (k, line)
                case .down: (3 - k, line)
                }
            }
            let lineTiles = positions.compactMap { p in tiles.first { $0.r == p.0 && $0.c == p.1 } }
            var slot = 0
            var i = 0
            while i < lineTiles.count {
                var t = lineTiles[i]
                t.merged = false
                if i + 1 < lineTiles.count, lineTiles[i + 1].value == t.value {
                    t.value *= 2
                    t.merged = true
                    gained += t.value
                    i += 2
                    moved = true
                } else {
                    i += 1
                }
                let p = positions[slot]
                if t.r != p.0 || t.c != p.1 { moved = true }
                t.r = p.0; t.c = p.1
                next.append(t)
                slot += 1
            }
        }
        guard moved else { return }
        GameFeedback.tap()
        tiles = next
        score = min(score + gained, 4_000_000)
        if gained > 0 { GameFeedback.merge() }
        if !won, tiles.contains(where: { $0.value >= 2048 }) {
            won = true; GameFeedback.success()
            GameCenterManager.shared.reportWin(.g2048)
        }
        spawn()
        if !canMove() { finish() } else { report(done: false) }
    }

    /// Online: sends the running score at most every 3 s, and always when the board is stuck.
    private func report(done: Bool) {
        guard let onReport else { return }
        guard done || (score != reportedScore && Date().timeIntervalSince(lastReport) > 3) else { return }
        lastReport = Date()
        reportedScore = score
        onReport(score, done)
    }

    private func canMove() -> Bool {
        if tiles.count < 16 { return true }
        for t in tiles {
            if tiles.contains(where: { ($0.r == t.r && abs($0.c - t.c) == 1 || $0.c == t.c && abs($0.r - t.r) == 1) && $0.value == t.value }) { return true }
        }
        return false
    }

    private func finish() {
        newBest = ScoreStore.record(.g2048, score: score)
        if !canMove() {
            GameFeedback.error()
            over = true
            report(done: true)
        }
    }
}

private struct TileView: View {
    let value: Int
    let size: CGFloat

    private var colors: [Color] {
        switch value {
        case 2: [Color(red: 0.16, green: 0.2, blue: 0.35), Color(red: 0.12, green: 0.15, blue: 0.28)]
        case 4: [Color(red: 0.2, green: 0.26, blue: 0.48), Color(red: 0.15, green: 0.2, blue: 0.4)]
        case 8: [Nova.blue, Nova.blue.opacity(0.75)]
        case 16: [Nova.cyan, Nova.blue]
        case 32: [Nova.violet, Nova.blue]
        case 64: [Nova.pink, Nova.violet]
        case 128: [Color(red: 1, green: 0.55, blue: 0.3), Nova.pink]
        case 256: [Color(red: 1, green: 0.75, blue: 0.2), Color(red: 1, green: 0.5, blue: 0.3)]
        case 512: [Color(red: 0.2, green: 0.95, blue: 0.6), Nova.cyan]
        case 1024: [Nova.cyan, Nova.violet]
        default: [.white, Nova.cyan]
        }
    }

    @State private var flash = 0.6

    var body: some View {
        Text("\(value)")
            .font(.system(size: value >= 1024 ? size * 0.3 : value >= 128 ? size * 0.36 : size * 0.42, weight: .heavy, design: .rounded))
            .minimumScaleFactor(0.5)
            .foregroundStyle(value >= 2048 ? Color(red: 0.03, green: 0.04, blue: 0.08) : .white)
            .shadow(color: .black.opacity(value >= 2048 ? 0 : 0.45), radius: 0, y: 1.5)
            .frame(width: size, height: size)
            .bevelTile(radius: 12, colors: colors, depth: 3.5, glow: value >= 8 ? colors.first : nil)
            .specularSheen(radius: 12, strength: 0.22)
            .overlay {
                // Spawn / merge flash.
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(flash))
                    .blendMode(.plusLighter).allowsHitTesting(false)
            }
            .pop(on: value, amount: 1.16)
            .onAppear { withAnimation(.easeOut(duration: 0.35)) { flash = 0 } }
            .onChange(of: value) {
                flash = 0.55
                withAnimation(.easeOut(duration: 0.3)) { flash = 0 }
            }
            .accessibilityLabel("Tuile \(value)")
    }
}
