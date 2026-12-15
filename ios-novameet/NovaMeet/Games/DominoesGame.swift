import SwiftUI

// MARK: - Tiles

/// Ivory-on-night domino tile with glowing pips.
struct DominoTileView: View {
    let tile: DominoTile
    var vertical = true
    var unit: CGFloat = 28
    var selected = false
    var dim = false
    var faceDown = false

    var body: some View {
        let w = vertical ? unit : unit * 2, h = vertical ? unit * 2 : unit
        let shape = RoundedRectangle(cornerRadius: unit * 0.22, style: .continuous)
        ZStack {
            shape.fill(faceDown
                       ? AnyShapeStyle(LinearGradient(colors: [Nova.blue, Nova.violet.mix(with: .black, by: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
                       : AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.98, blue: 0.94), Color(red: 0.88, green: 0.86, blue: 0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            // Rounded bevel along the edges.
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .clear, .black.opacity(0.22)], startPoint: .topLeading, endPoint: .bottomTrailing),
                               lineWidth: max(1, unit * 0.08))
            if faceDown {
                Image(systemName: "sparkle").font(.system(size: unit * 0.5, weight: .bold)).foregroundStyle(.white.opacity(0.75))
            } else {
                if vertical {
                    VStack(spacing: 0) {
                        pips(tile.a).frame(height: unit)
                        divider.frame(width: unit * 0.7, height: max(1.2, unit * 0.06))
                        pips(tile.b).frame(height: unit)
                    }
                } else {
                    HStack(spacing: 0) {
                        pips(tile.a).frame(width: unit)
                        divider.frame(width: max(1.2, unit * 0.06), height: unit * 0.7)
                        pips(tile.b).frame(width: unit)
                    }
                }
                // Brass centre pin.
                Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.92, blue: 0.6), Nova.amber.mix(with: .black, by: 0.35)],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: unit * 0.08))
                    .frame(width: unit * 0.15, height: unit * 0.15)
            }
        }
        .frame(width: w, height: h)
        .specularSheen(radius: unit * 0.22, strength: faceDown ? 0.3 : 0.4)
        .overlay(shape.strokeBorder(selected ? Nova.amber : Color.black.opacity(0.25), lineWidth: selected ? 2.5 : 0.6))
        // Thickness of the tile.
        .background(shape.fill(faceDown ? Color(red: 0.12, green: 0.08, blue: 0.3) : Color(red: 0.62, green: 0.58, blue: 0.5)).offset(y: max(1.5, unit * 0.1)))
        .shadow(color: selected ? Nova.amber.opacity(0.8) : .black.opacity(0.5), radius: selected ? 10 : 3, y: selected ? 0 : 3)
        .opacity(dim ? 0.45 : 1)
        .accessibilityLabel(faceDown ? "Domino caché" : "Domino \(tile.a)-\(tile.b)")
    }

    private var divider: some View {
        Rectangle().fill(LinearGradient(colors: [.black.opacity(0.35), .white.opacity(0.7)], startPoint: .top, endPoint: .bottom))
    }

    private func pips(_ n: Int) -> some View {
        // 3x3 grid positions for 0...6.
        let layout: [[(Int, Int)]] = [
            [], [(1, 1)], [(0, 0), (2, 2)], [(0, 0), (1, 1), (2, 2)],
            [(0, 0), (0, 2), (2, 0), (2, 2)], [(0, 0), (0, 2), (1, 1), (2, 0), (2, 2)],
            [(0, 0), (1, 0), (2, 0), (0, 2), (1, 2), (2, 2)],
        ]
        let dot = unit * 0.17
        let color = n == 6 || n == 5 ? Nova.pink : n >= 3 ? Nova.blue : Nova.bg
        return GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let step = s * 0.28
            ZStack {
                ForEach(Array(layout[min(max(n, 0), 6)].enumerated()), id: \.offset) { _, p in
                    // Carved pip: dark cavity, coloured inlay, light lip at the bottom.
                    Circle().fill(RadialGradient(colors: [color.mix(with: .white, by: 0.15), color.mix(with: .black, by: 0.45)],
                                                 center: UnitPoint(x: 0.6, y: 0.7), startRadius: 0, endRadius: dot * 0.6))
                        .overlay(Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.55), .white.opacity(0.85)], startPoint: .top, endPoint: .bottom),
                                                       lineWidth: max(0.5, dot * 0.14)))
                        .frame(width: dot, height: dot)
                        .position(x: g.size.width / 2 + CGFloat(p.1 - 1) * step, y: g.size.height / 2 + CGFloat(p.0 - 1) * step)
                }
            }
        }
    }
}

/// The chain of played tiles, scrolling sideways; doubles stand upright.
struct DominoChainView: View {
    let chain: [DominoTile]
    var lastSide: String? = nil

    var body: some View {
        GeometryReader { geo in
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    Color.clear.frame(width: 1).id("start")
                    ForEach(Array(chain.enumerated()), id: \.offset) { _, t in
                        DominoTileView(tile: t, vertical: t.isDouble, unit: 24)
                            .transition(.asymmetric(insertion: .scale(scale: 1.5).combined(with: .opacity).combined(with: .offset(y: -18)),
                                                    removal: .opacity))
                    }
                    Color.clear.frame(width: 1).id("end")
                }
                .padding(.horizontal, 20)
                .frame(minWidth: geo.size.width, minHeight: 64)
            }
            .frame(height: 76)
            .background {
                // Textured felt table (Dominos theme).
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: GameKind.dominoes.theme.boardFill, startPoint: .top, endPoint: .bottom))
                    GameMaterialTexture(material: .feutre, opacity: 0.9).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    RadialGradient(colors: [Color.white.opacity(0.07), .clear], center: .top, startRadius: 4, endRadius: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.black.opacity(0.6), lineWidth: 5).blur(radius: 4)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Nova.amber.opacity(0.45), lineWidth: 1.2))
            .overlay {
                if chain.isEmpty {
                    Text("Posez la première tuile").font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary)
                }
            }
            .onChange(of: chain.count) {
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(lastSide == "left" ? "start" : "end") }
            }
        }
        }
        .frame(height: 76)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: chain.count)
    }
}

/// The player's hand; playable tiles lift up.
struct DominoHandView: View {
    let hand: [DominoTile]
    let ends: (Int, Int)?
    let active: Bool
    @Binding var selected: DominoTile?
    /// Staggered entrance when the hand is dealt (solo only; frozen under Reduce Motion).
    var dealStagger = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dealt = false
    private var dealActive: Bool { dealStagger && !reduceMotion }

    var body: some View {
        GeometryReader { geo in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(hand.enumerated()), id: \.offset) { i, t in
                    let playable = active && (DominoRules.canPlay(t, ends: ends, side: .left) || DominoRules.canPlay(t, ends: ends, side: .right))
                    Button {
                        guard playable else { GameFeedback.error(); return }
                        GameFeedback.tap()
                        selected = selected == t ? nil : t
                    } label: {
                        DominoTileView(tile: t, unit: 30, selected: selected == t, dim: active && !playable)
                    }
                    .buttonStyle(PressableStyle())
                    .offset(y: (selected == t ? -12 : playable ? -4 : 0) + (dealActive && !dealt ? 26 : 0))
                    .scaleEffect(dealActive && !dealt ? 0.7 : 1)
                    .opacity(dealActive && !dealt ? 0 : 1)
                    .animation(dealActive ? .spring(response: 0.4, dampingFraction: 0.75).delay(Double(i) * 0.055) : nil, value: dealt)
                }
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
            .frame(minWidth: geo.size.width)
        }
        }
        .frame(height: 90)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: selected)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hand)
        .onAppear {
            dealt = true
        }
    }
}

/// Buttons to choose the end when the tile fits both.
struct DominoSidePicker: View {
    let tile: DominoTile
    let ends: (Int, Int)?
    let onPick: (DominoSide) -> Void

    var body: some View {
        let left = DominoRules.canPlay(tile, ends: ends, side: .left)
        let right = DominoRules.canPlay(tile, ends: ends, side: .right)
        HStack(spacing: 10) {
            sideButton("Gauche", icon: "arrow.left", enabled: left || ends == nil) { onPick(.left) }
            sideButton("Droite", icon: "arrow.right", enabled: right || ends == nil, trailing: true) { onPick(.right) }
        }
    }

    private func sideButton(_ t: String, icon: String, enabled: Bool, trailing: Bool = false, action: @escaping () -> Void) -> some View {
        Button { GameFeedback.tap(); action() } label: {
            HStack(spacing: 6) {
                if !trailing { Image(systemName: icon) }
                Text(t)
                if trailing { Image(systemName: icon) }
            }
            .font(.subheadline.weight(.bold)).foregroundStyle(enabled ? Nova.bg : .white.opacity(0.4))
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(enabled ? AnyShapeStyle(Nova.amber) : AnyShapeStyle(Color.white.opacity(0.06)), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
    }
}

/// Small opponent chip with the number of tiles left.
struct DominoSeatChip: View {
    let name: String
    let count: Int
    let color: Color
    let active: Bool
    let score: Int

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(name).font(.caption.weight(.bold)).foregroundStyle(.white).lineLimit(1)
            }
            HStack(spacing: 2) {
                ForEach(0..<min(count, 7), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.75)).frame(width: 6, height: 12)
                }
                if count > 7 { Text("+\(count - 7)").font(.system(size: 9, weight: .bold)).foregroundStyle(color) }
            }
            .frame(height: 12)
            Text("\(score) pts").font(.caption2.monospacedDigit()).foregroundStyle(Nova.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .glass(14, glow: active)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(active ? color : .clear, lineWidth: 1.5))
        .animation(.easeOut(duration: 0.2), value: active)
    }
}

private func pipCount(_ hand: [DominoTile]) -> Int { hand.reduce(0) { $0 + $1.pips } }

// MARK: - Solo against computer players

struct DominoesGameView: View {
    let launch: GameLaunch

    @State private var hands: [[DominoTile]] = []
    @State private var pile: [DominoTile] = []
    @State private var chain: [DominoTile] = []
    @State private var ends: (Int, Int)?
    @State private var turn = 0
    @State private var passes = 0
    @State private var scores: [Int] = []
    @State private var selected: DominoTile?
    @State private var lastSide: String?
    @State private var lastWinner: Int?
    @State private var roundText: String?
    @State private var over = false
    @State private var log = ""
    @State private var aiTask: Task<Void, Never>?
    @State private var started = false
    @State private var dealTick = 0

    private var n: Int { max(2, min(4, launch.players)) }
    private var target: Int { launch.settings.dominoTarget }
    private var names: [String] { ["Vous", "Nova", "Pixel", "Orbit"] }
    private var myTurn: Bool { turn == 0 && roundText == nil && !over }
    private var myHand: [DominoTile] { hands.first ?? [] }
    private var canMove: Bool { DominoRules.hasMove(myHand, ends: ends) }

    var body: some View {
        GameScreen(title: "Dominos", kind: .dominoes, onRestart: newMatch) {
            ZStack {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        ForEach(1..<max(n, 2), id: \.self) { i in
                            DominoSeatChip(name: names[i], count: hands.indices.contains(i) ? hands[i].count : 0,
                                           color: boardGamePlayerColors[i], active: turn == i && roundText == nil,
                                           score: scores.indices.contains(i) ? scores[i] : 0)
                        }
                    }
                    .padding(.horizontal, 14)
                    HStack {
                        Label("Pioche \(pile.count)", systemImage: "square.stack.fill").font(.caption.weight(.bold)).foregroundStyle(Nova.secondary)
                        Spacer()
                        Text("Objectif \(target)").font(.caption.weight(.bold)).foregroundStyle(Nova.amber)
                    }
                    .padding(.horizontal, 18)
                    DominoChainView(chain: chain, lastSide: lastSide).padding(.horizontal, 14)
                    Text(log).font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary).frame(height: 20)
                        .contentTransition(.opacity)
                    Spacer(minLength: 0)
                    controls.padding(.horizontal, 14)
                    HStack {
                        ScorePill(label: "Vous", value: "\(scores.first ?? 0)", highlight: myTurn)
                        Spacer()
                        Text(myTurn ? "À vous de jouer" : roundText == nil ? "\(names[min(turn, 3)]) réfléchit…" : "")
                            .font(.subheadline.weight(.bold)).foregroundStyle(myTurn ? Nova.amber : Nova.secondary)
                    }
                    .padding(.horizontal, 16)
                    DominoHandView(hand: myHand, ends: ends, active: myTurn, selected: $selected, dealStagger: true)
                        .id(dealTick)
                        .padding(.bottom, 8)
                }
                .padding(.top, 10)
                if let roundText, !over {
                    roundCard(roundText)
                }
                if over {
                    let won = scores.first ?? 0 >= target
                    GameOverCard(title: won ? "Victoire !" : "\(names[scores.firstIndex(where: { $0 >= target }) ?? 1]) gagne",
                                 subtitle: (0..<n).map { "\(names[$0]) \(scores[$0])" }.joined(separator: " · "),
                                 kind: .dominoes, onReplay: newMatch)
                }
            }
            .animation(.easeOut(duration: 0.25), value: roundText)
            .animation(.easeOut(duration: 0.25), value: over)
        }
        .onAppear { if !started { started = true; newMatch() } }
        .onDisappear { aiTask?.cancel() }
    }

    @ViewBuilder private var controls: some View {
        if myTurn {
            if let s = selected {
                DominoSidePicker(tile: s, ends: ends) { side in play(0, s, side) }
            } else if !canMove {
                GradientButton(title: pile.isEmpty ? "Passer" : "Piocher") {
                    if pile.isEmpty { pass(0) } else { draw(0) }
                }
            } else {
                Text("Touchez une tuile surélevée").font(.footnote).foregroundStyle(Nova.secondary).frame(height: 44)
            }
        } else {
            Color.clear.frame(height: 44)
        }
    }

    private func roundCard(_ text: String) -> some View {
        VStack(spacing: 12) {
            Text("Fin de la manche").font(.title2.weight(.heavy)).foregroundStyle(Nova.amber)
            Text(text).font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center)
            ForEach(1..<n, id: \.self) { i in
                HStack(spacing: 3) {
                    Text(names[i]).font(.caption.weight(.bold)).foregroundStyle(boardGamePlayerColors[i]).frame(width: 50, alignment: .leading)
                    ForEach(hands[i], id: \.self) { DominoTileView(tile: $0, vertical: true, unit: 13) }
                    Spacer(minLength: 0)
                }
            }
            GradientButton(title: "Manche suivante") { nextRound() }
        }
        .padding(22).glass(26, glow: true).padding(24)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }

    // Flow

    private func newMatch() {
        aiTask?.cancel()
        scores = Array(repeating: 0, count: n)
        lastWinner = nil
        over = false
        deal()
    }

    private func deal() {
        let deck = DominoRules.set().shuffled()
        let size = DominoRules.handSize(n)
        hands = (0..<n).map { Array(deck[($0 * size)..<($0 * size + size)]) }
        pile = Array(deck[(n * size)...])
        chain = []
        ends = nil
        passes = 0
        selected = nil
        roundText = nil
        turn = lastWinner ?? DominoRules.opener(hands)
        log = turn == 0 ? "Vous commencez" : "\(names[turn]) commence"
        dealTick += 1
        GameFeedback.deal()
        scheduleAI()
    }

    private func nextRound() {
        if scores.contains(where: { $0 >= target }) { over = true; return }
        deal()
    }

    private func play(_ p: Int, _ t: DominoTile, _ side: DominoSide) {
        guard let placed = DominoRules.place(chain, ends: ends, tile: t, side: side) else { GameFeedback.error(); return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            chain = placed.chain
            ends = placed.ends
            hands[p].removeAll { $0.same(t) }
        }
        lastSide = side.rawValue
        selected = nil
        passes = 0
        log = "\(names[p]) pose \(t.a)-\(t.b)"
        GameFeedback.drop()
        if hands[p].isEmpty { endRound(winner: p, blocked: false); return }
        advance()
    }

    private func draw(_ p: Int) {
        guard !pile.isEmpty else { return }
        hands[p].append(pile.removeLast())
        log = "\(names[p]) pioche"
        if p == 0 { GameFeedback.tap() }
    }

    private func pass(_ p: Int) {
        passes += 1
        log = "\(names[p]) passe"
        if passes >= n {
            // Blocked: the lightest hand wins.
            let totals = hands.map(pipCount)
            let low = totals.min() ?? 0
            let winners = totals.indices.filter { totals[$0] == low }
            endRound(winner: winners.count == 1 ? winners[0] : nil, blocked: true)
            return
        }
        advance()
    }

    private func advance() {
        turn = (turn + 1) % n
        scheduleAI()
    }

    private func endRound(winner: Int?, blocked: Bool) {
        aiTask?.cancel()
        if let w = winner {
            let pts = hands.indices.filter { $0 != w }.reduce(0) { $0 + pipCount(hands[$1]) }
            scores[w] += pts
            lastWinner = w
            roundText = (blocked ? "Partie bloquée. " : "") + (w == 0 ? "Vous marquez \(pts) points." : "\(names[w]) marque \(pts) points.")
            w == 0 ? GameFeedback.success() : GameFeedback.error()
            if scores[w] >= target, w == 0 { GameCenterManager.shared.reportWin(.dominoes) }
        } else {
            lastWinner = nil
            roundText = "Partie bloquée, égalité : personne ne marque."
        }
    }

    private func scheduleAI() {
        aiTask?.cancel()
        guard turn != 0, roundText == nil, !over else { return }
        let p = turn
        aiTask = Task {
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled, turn == p, roundText == nil else { return }
            aiMove(p)
        }
    }

    private func aiMove(_ p: Int) {
        while !DominoRules.hasMove(hands[p], ends: ends) && !pile.isEmpty { draw(p) }
        var options: [(DominoTile, DominoSide)] = []
        for t in hands[p] {
            for s in [DominoSide.left, .right] where DominoRules.canPlay(t, ends: ends, side: s) {
                options.append((t, s))
            }
        }
        guard !options.isEmpty else { pass(p); return }
        let choice: (DominoTile, DominoSide)
        switch launch.difficulty {
        case .easy:
            choice = options.randomElement()!
        case .medium:
            choice = options.max { $0.0.pips < $1.0.pips }!
        case .hard:
            // Keep numbers we hold many of open, shed doubles and heavy tiles early.
            let hand = hands[p]
            func value(_ o: (DominoTile, DominoSide)) -> Int {
                let open: Int
                if let e = ends {
                    let matched = o.1 == .left ? e.0 : e.1
                    open = o.0.a == matched ? o.0.b : o.0.a
                } else { open = o.0.b }
                let support = hand.filter { !$0.same(o.0) && ($0.a == open || $0.b == open) }.count
                return o.0.pips * 2 + (o.0.isDouble ? 8 : 0) + support * 5
            }
            choice = options.max { value($0) < value($1) }!
        }
        play(p, choice.0, choice.1)
    }
}

// MARK: - Online board

struct DominoesRoomBoard: View {
    let st: JSONValue
    let priv: JSONValue
    let mySeat: Int?
    let busy: Bool
    let name: (Int) -> String
    let color: (Int) -> Color
    let send: (JSONValue) async -> Void

    @State private var selected: DominoTile?

    private var order: [Int] { st["order"].ints }
    private var turnSeat: Int? { st["turn"].int.flatMap { order.indices.contains($0) ? order[$0] : nil } }
    private var playing: Bool { st["phase"].string == "play" }
    private var myTurn: Bool { playing && turnSeat != nil && turnSeat == mySeat }
    private var handOK: Bool { priv["key"].string == "\(st["nonce"].string ?? ""):\(st["hand_no"].int ?? 0)" }
    private var hand: [DominoTile] { handOK ? priv["hand"].array.compactMap(DominoTile.init(json:)) : [] }
    private var chain: [DominoTile] { st["chain"].array.compactMap(DominoTile.init(json:)) }
    private var ends: (Int, Int)? { let e = st["ends"].ints; return e.count == 2 ? (e[0], e[1]) : nil }
    private var canMove: Bool { DominoRules.hasMove(hand, ends: ends) }
    private var pileCount: Int { st["pile_count"].int ?? 0 }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(order.filter { $0 != mySeat }, id: \.self) { s in
                    DominoSeatChip(name: name(s), count: st["counts"][seat: s].int ?? 0, color: color(s),
                                   active: turnSeat == s && playing, score: st["scores"][seat: s].int ?? 0)
                }
            }
            HStack {
                Label("Pioche \(pileCount)", systemImage: "square.stack.fill").font(.caption.weight(.bold)).foregroundStyle(Nova.secondary)
                Spacer()
                Text("Objectif \(st["target"].int ?? 50)").font(.caption.weight(.bold)).foregroundStyle(Nova.amber)
            }
            DominoChainView(chain: chain, lastSide: st["last"]["side"].string)
            Text(lastText).font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary).frame(height: 18)
            if playing {
                controls
                HStack {
                    if let me = mySeat { ScorePill(label: "Vous", value: "\(st["scores"][seat: me].int ?? 0)", highlight: myTurn) }
                    Spacer()
                    Text(myTurn ? "À vous de jouer" : turnSeat.map { "Au tour de \(name($0))" } ?? "")
                        .font(.subheadline.weight(.bold)).foregroundStyle(myTurn ? Nova.amber : Nova.secondary)
                }
                if !handOK {
                    ProgressView().tint(Nova.amber).frame(height: 76)
                } else {
                    DominoHandView(hand: hand, ends: ends, active: myTurn && !busy, selected: $selected)
                }
            } else {
                roundEnd
            }
        }
        .onChange(of: myTurn) { _, mine in
            selected = nil
            if mine { GameFeedback.tap() }
        }
    }

    private var lastText: String {
        let last = st["last"]
        guard let s = last["seat"].int else { return "" }
        let who = s == mySeat ? "Vous" : name(s)
        switch last["type"].string {
        case "play":
            let t = last["tile"].ints
            return t.count == 2 ? "\(who) · \(t[0])-\(t[1])" : who
        case "draw": return "\(who) · pioche"
        case "pass": return "\(who) · passe"
        default: return ""
        }
    }

    @ViewBuilder private var controls: some View {
        if myTurn {
            if let s = selected {
                DominoSidePicker(tile: s, ends: ends) { side in
                    selected = nil
                    Task { await send(["type": "play", "tile": s.json, "side": .string(side.rawValue)]) }
                }
            } else if handOK && !canMove {
                GradientButton(title: pileCount == 0 ? "Passer" : "Piocher", loading: busy, enabled: !busy) {
                    Task { await send(["type": pileCount == 0 ? "pass" : "draw"]) }
                }
            } else {
                Text("Touchez une tuile surélevée").font(.footnote).foregroundStyle(Nova.secondary).frame(height: 44)
            }
        } else {
            Color.clear.frame(height: 44)
        }
    }

    private var roundEnd: some View {
        let res = st["round_result"]
        let winner = res["winner"].int
        let headline: String = if let w = winner {
            "\(w == mySeat ? "Vous marquez" : name(w) + " marque") \(res["points"].int ?? 0) points"
        } else { "Partie bloquée, égalité" }
        return VStack(spacing: 10) {
            Text("Fin de la manche").font(.title3.weight(.heavy)).foregroundStyle(Nova.amber)
            Text((res["blocked"].bool && winner != nil ? "Partie bloquée. " : "") + headline)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
            ForEach(order, id: \.self) { s in
                let tiles = st["revealed"][seat: s].array.compactMap(DominoTile.init(json:))
                HStack(spacing: 3) {
                    Text(s == mySeat ? "Vous" : name(s)).font(.caption.weight(.bold)).foregroundStyle(color(s)).frame(width: 60, alignment: .leading).lineLimit(1)
                    ForEach(Array(tiles.enumerated()), id: \.offset) { _, t in DominoTileView(tile: t, unit: 13) }
                    Spacer(minLength: 0)
                    Text("\(st["scores"][seat: s].int ?? 0)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                }
            }
            if let u = parseRoomDate(st["until"].string) {
                HStack { Text("Manche suivante").font(.caption).foregroundStyle(Nova.secondary); Countdown(until: u) }
            }
        }
        .padding(16).glass(20, glow: true)
    }
}
