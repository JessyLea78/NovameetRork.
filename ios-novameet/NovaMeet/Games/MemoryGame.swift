import SwiftUI

struct MemoryCard: Identifiable, Equatable {
    let id: Int
    let symbol: String
    let color: Color
    var faceUp = false
    var matched = false
}

struct MemoryGameView: View {
    let launch: GameLaunch

    static let symbols: [(String, Color)] = [
        ("star.fill", Nova.cyan), ("heart.fill", Nova.pink), ("bolt.fill", Color(red: 1, green: 0.75, blue: 0.2)),
        ("moon.stars.fill", Nova.violet), ("flame.fill", Color(red: 1, green: 0.5, blue: 0.3)), ("leaf.fill", Color(red: 0.2, green: 0.95, blue: 0.6)),
        ("music.note", Nova.blue), ("gamecontroller.fill", Nova.cyan), ("airplane", Nova.pink),
        ("globe.europe.africa.fill", Nova.blue), ("camera.fill", Nova.violet), ("crown.fill", Color(red: 1, green: 0.75, blue: 0.2)),
    ]

    @State private var cards: [MemoryCard] = []
    @State private var selection: [Int] = []
    @State private var moves = 0
    @State private var started: Date?
    @State private var elapsed = 0
    @State private var finished = false
    @State private var finalScore = 0
    @State private var newBest = false
    @State private var busy = false
    @State private var epoch = 0
    @State private var player = 0
    @State private var pairsBy = [0, 0]

    private var local2: Bool { launch.mode == .local2 }
    private var pairCount: Int { launch.difficulty == .easy ? 6 : launch.difficulty == .medium ? 8 : 12 }
    private var columns: Int { pairCount == 12 ? 4 : pairCount == 8 ? 4 : 3 }

    var body: some View {
        GameScreen(title: "Memory", kind: .memory, onRestart: start) {
            ZStack {
                VStack(spacing: 16) {
                    hud
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
                        ForEach(cards) { card in
                            MemoryCardView(card: card)
                                .aspectRatio(0.78, contentMode: .fit)
                                .onTapGesture { flip(card.id) }
                        }
                    }
                    .padding(.horizontal, 16)
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
                if finished {
                    if local2 {
                        GameOverCard(title: pairsBy[0] == pairsBy[1] ? "Égalité !" : "Joueur \(pairsBy[0] > pairsBy[1] ? 1 : 2) gagne !",
                                     subtitle: "\(pairsBy[0]) paires contre \(pairsBy[1])", kind: .memory, onReplay: start)
                    } else {
                        GameOverCard(title: "Toutes les paires !", subtitle: "\(moves) coups en \(elapsed) s",
                                     score: finalScore, newBest: newBest, kind: .memory, onReplay: start)
                    }
                }
            }
            .animation(.easeOut(duration: 0.25), value: finished)
        }
        .onAppear { if cards.isEmpty { start() } }
        // Task-based clock (no Timer): runs only while a game is started and unfinished.
        .task(id: started) {
            guard started != nil else { return }
            while !Task.isCancelled, let started, !finished {
                elapsed = Int(Date().timeIntervalSince(started))
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder
    private var hud: some View {
        HStack(spacing: 10) {
            if local2 {
                ScorePill(label: "Joueur 1", value: "\(pairsBy[0])", highlight: player == 0)
                ScorePill(label: "Joueur 2", value: "\(pairsBy[1])", highlight: player == 1)
            } else {
                ScorePill(label: "Coups", value: "\(moves)")
                ScorePill(label: "Temps", value: "\(elapsed) s")
                ScorePill(label: "Record", value: "\(ScoreStore.best(.memory))")
            }
        }
    }

    private func start() {
        epoch += 1
        let chosen = Array(Self.symbols.shuffled().prefix(pairCount))
        var deck: [MemoryCard] = []
        for (i, s) in chosen.enumerated() {
            deck.append(MemoryCard(id: i * 2, symbol: s.0, color: s.1))
            deck.append(MemoryCard(id: i * 2 + 1, symbol: s.0, color: s.1))
        }
        cards = deck.shuffled()
        selection = []
        moves = 0
        elapsed = 0
        started = nil
        finished = false
        newBest = false
        busy = false
        player = 0
        pairsBy = [0, 0]
    }

    private func flip(_ id: Int) {
        guard !busy, let i = cards.firstIndex(where: { $0.id == id }), !cards[i].faceUp, !cards[i].matched else { return }
        if started == nil { started = Date() }
        Haptics.soft(); GameSFX.shared.play(.flip)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { cards[i].faceUp = true }
        selection.append(i)
        guard selection.count == 2 else { return }
        moves += 1
        let a = selection[0], b = selection[1]
        selection = []
        if cards[a].symbol == cards[b].symbol {
            GameFeedback.success()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                cards[a].matched = true
                cards[b].matched = true
            }
            pairsBy[player] += 1
            if cards.allSatisfy(\.matched) { complete() }
        } else {
            busy = true
            let e = epoch
            Task {
                try? await Task.sleep(for: .milliseconds(800))
                guard e == epoch else { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    cards[a].faceUp = false
                    cards[b].faceUp = false
                }
                if local2 { player = 1 - player }
                busy = false
            }
        }
    }

    private func complete() {
        if let started { elapsed = Int(Date().timeIntervalSince(started)) }
        if !local2 {
            let timeBonus = max(0, pairCount * 20 - elapsed) * 5
            let moveBonus = max(0, pairCount * 2 - moves) * 25
            finalScore = min(pairCount * 50 + timeBonus + moveBonus, 5000)
            newBest = ScoreStore.record(.memory, score: finalScore)
            GameCenterManager.shared.reportWin(.memory)
        }
        let e = epoch
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard e == epoch else { return }
            finished = true
        }
    }
}

struct MemoryCardView: View {
    let card: MemoryCard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var shown: Bool { card.faceUp || card.matched }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            // Back: lacquered violet with an engraved lattice and the Nova star.
            ZStack {
                shape.fill(LinearGradient(colors: [Nova.blue, Nova.violet.mix(with: .black, by: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                GameMaterialTexture(material: .velours, opacity: 0.7).clipShape(shape)
                MemoryBackPattern().clipShape(shape)
                shape.strokeBorder(Color.white.opacity(0.3), lineWidth: 1).padding(5)
                Image(systemName: "sparkle").font(.system(size: 22, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [.white, Nova.cyan], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Nova.cyan, radius: 6)
            }
            .specularSheen(radius: 14, strength: 0.3)
            .opacity(shown ? 0 : 1)
            // Face.
            ZStack {
                shape.fill(LinearGradient(colors: [Color(red: 0.13, green: 0.16, blue: 0.3), Color(red: 0.06, green: 0.08, blue: 0.17)], startPoint: .top, endPoint: .bottom))
                RadialGradient(colors: [card.color.opacity(card.matched ? 0.45 : 0.25), .clear], center: .center, startRadius: 2, endRadius: 50)
                    .clipShape(shape)
                Image(systemName: card.symbol).font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [card.color.mix(with: .white, by: 0.4), card.color], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.5), radius: 0, y: 2)
                    .shadow(color: card.color.opacity(0.8), radius: card.matched ? 10 : 4)
            }
            .specularSheen(radius: 14, strength: 0.18)
            .scaleEffect(x: -1)
            .opacity(shown ? 1 : 0)
        }
        .overlay(shape.strokeBorder(card.matched ? card.color.opacity(0.9) : .white.opacity(0.16), lineWidth: card.matched ? 2 : 1))
        .background(shape.fill(Color.black.opacity(0.55)).offset(y: 3))
        .shadow(color: card.matched ? card.color.opacity(0.6) : .black.opacity(0.35), radius: card.matched ? 10 : 4, y: 3)
        .rotation3DEffect(.degrees(reduceMotion ? 0 : (shown ? 180 : 0)), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
        .keyframeAnimator(initialValue: 1.0, trigger: shown) { v, s in
            v.scaleEffect(s)
        } keyframes: { _ in
            CubicKeyframe(1.1, duration: 0.14)
            SpringKeyframe(1, duration: 0.3, spring: .bouncy)
        }
        .pop(on: card.matched, amount: 1.12)
        .scaleEffect(card.matched ? 0.95 : 1)
        .contentShape(Rectangle())
        .accessibilityLabel(card.faceUp || card.matched ? card.symbol : "Carte cachée")
        .accessibilityAddTraits(.isButton)
    }
}

/// Engraved diamond lattice for the back of Memory cards.
private struct MemoryBackPattern: View, Equatable {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            let step: CGFloat = 9
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x + size.height, y: size.height))
                p.move(to: CGPoint(x: x + size.height, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            ctx.stroke(p, with: .color(.white.opacity(0.09)), lineWidth: 1)
        }
        .drawingGroup()
        .allowsHitTesting(false)
    }
}
