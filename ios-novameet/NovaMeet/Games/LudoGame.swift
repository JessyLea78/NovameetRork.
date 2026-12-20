import SwiftUI

/// Ludo on a 15×15 grid. Progress: -1 base, 0…50 shared track, 51…55 home column, 56 finished.
nonisolated enum LudoRules {
    struct P: Hashable { let x: Int; let y: Int }

    static let track: [P] = {
        var p: [P] = []
        for x in 1...5 { p.append(P(x: x, y: 6)) }
        for y in stride(from: 5, through: 0, by: -1) { p.append(P(x: 6, y: y)) }
        p.append(P(x: 7, y: 0)); p.append(P(x: 8, y: 0))
        for y in 1...5 { p.append(P(x: 8, y: y)) }
        for x in 9...14 { p.append(P(x: x, y: 6)) }
        p.append(P(x: 14, y: 7)); p.append(P(x: 14, y: 8))
        for x in stride(from: 13, through: 9, by: -1) { p.append(P(x: x, y: 8)) }
        for y in 9...14 { p.append(P(x: 8, y: y)) }
        p.append(P(x: 7, y: 14)); p.append(P(x: 6, y: 14))
        for y in stride(from: 13, through: 9, by: -1) { p.append(P(x: 6, y: y)) }
        for x in stride(from: 5, through: 0, by: -1) { p.append(P(x: x, y: 8)) }
        p.append(P(x: 0, y: 7)); p.append(P(x: 0, y: 6))
        return p
    }()

    static let starts = [0, 13, 26, 39]
    static let safe: Set<Int> = [0, 13, 26, 39, 8, 21, 34, 47]

    static func home(_ seat: Int, _ k: Int) -> P { // k = 1…5
        switch seat {
        case 0: P(x: k, y: 7)
        case 1: P(x: 7, y: k)
        case 2: P(x: 14 - k, y: 7)
        default: P(x: 7, y: 14 - k)
        }
    }

    /// Top-left cell of each seat's base quadrant.
    static func baseOrigin(_ seat: Int) -> P {
        switch seat {
        case 0: P(x: 0, y: 0)
        case 1: P(x: 9, y: 0)
        case 2: P(x: 9, y: 9)
        default: P(x: 0, y: 9)
        }
    }

    static func absolute(_ seat: Int, _ progress: Int) -> Int? {
        guard (0...50).contains(progress) else { return nil }
        return (starts[seat] + progress) % 52
    }

    static func target(_ progress: Int, roll: Int) -> Int? {
        if progress == -1 { return roll == 6 ? 0 : nil }
        if progress == 56 { return nil }
        let t = progress + roll
        return t <= 56 ? t : nil
    }

    static func movable(_ tokens: [[Int]], seat: Int, roll: Int) -> [Int] {
        (0..<4).filter { target(tokens[seat][$0], roll: roll) != nil }
    }

    /// Opponent tokens (seat, index) captured by landing on `progress`.
    static func captures(_ tokens: [[Int]], seats: [Int], seat: Int, progress: Int) -> [(Int, Int)] {
        guard let a = absolute(seat, progress), !safe.contains(a) else { return [] }
        var out: [(Int, Int)] = []
        for s in seats where s != seat {
            for i in 0..<4 where absolute(s, tokens[s][i]) == a { out.append((s, i)) }
        }
        return out
    }

    /// Number of opponent tokens that could reach this absolute cell with one roll.
    static func danger(_ tokens: [[Int]], seats: [Int], seat: Int, abs a: Int) -> Int {
        guard !safe.contains(a) else { return 0 }
        var n = 0
        for s in seats where s != seat {
            for i in 0..<4 {
                guard let oa = absolute(s, tokens[s][i]) else { continue }
                let d = (a - oa + 52) % 52
                if (1...6).contains(d) && tokens[s][i] + d <= 50 { n += 1 }
            }
        }
        return n
    }

    static func aiChoice(_ tokens: [[Int]], seats: [Int], seat: Int, roll: Int, difficulty: GameDifficulty) -> Int? {
        let options = movable(tokens, seat: seat, roll: roll)
        guard !options.isEmpty else { return nil }
        if difficulty == .easy { return options.randomElement() }
        func score(_ i: Int) -> Int {
            let from = tokens[seat][i]
            guard let to = target(from, roll: roll) else { return Int.min }
            var s = 0
            if to == 56 { s += 900 }
            s += captures(tokens, seats: seats, seat: seat, progress: to).count * 700
            if from == -1 { s += 500 }
            if to > 50 && from <= 50 { s += 350 }
            if let a = absolute(seat, to), safe.contains(a) { s += 150 }
            s += to
            if difficulty == .hard {
                if let a = absolute(seat, to) { s -= danger(tokens, seats: seats, seat: seat, abs: a) * 260 }
                if let a = absolute(seat, from) { s += danger(tokens, seats: seats, seat: seat, abs: a) * 200 }
            }
            return s
        }
        return options.max { score($0) < score($1) }
    }
}

struct LudoGameView: View {
    let launch: GameLaunch
    static let colors: [Color] = [Nova.pink, Color(red: 0.2, green: 0.95, blue: 0.6), Color(red: 1, green: 0.75, blue: 0.2), Nova.cyan]
    static let names = ["Rose", "Vert", "Jaune", "Cyan"]

    @State private var tokens: [[Int]] = Array(repeating: Array(repeating: -1, count: 4), count: 4)
    @State private var turnIndex = 0
    @State private var die = 6
    @State private var rolled = false
    @State private var rolling = false
    @State private var busy = false
    @State private var options: [Int] = []
    @State private var message = ""
    @State private var winner: Int?
    /// Bumped on restart / leave so pending AI and animation steps stop.
    @State private var epoch = 0

    private var seats: [Int] {
        switch min(max(launch.players, 2), 4) {
        case 2: [0, 2]
        case 3: [0, 1, 2]
        default: [0, 1, 2, 3]
        }
    }
    private var seat: Int { seats[turnIndex] }
    private var vsAI: Bool { launch.mode == .vsAI }
    private func isAI(_ s: Int) -> Bool { vsAI && s != seats[0] }
    private func name(_ s: Int) -> String {
        if vsAI { return s == seats[0] ? "Vous" : "IA \(Self.names[s])" }
        return Self.names[s]
    }

    var body: some View {
        GameScreen(title: "Ludo", kind: .ludo, onRestart: start) {
            ZStack {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        ForEach(seats, id: \.self) { s in
                            VStack(spacing: 2) {
                                Circle().fill(Self.colors[s]).frame(width: 10, height: 10)
                                Text(name(s)).font(.caption2.weight(.bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                                Text("\(tokens[s].filter { $0 == 56 }.count)/4").font(.caption.monospacedDigit()).foregroundStyle(Nova.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .glass(14, glow: s == seat && winner == nil)
                        }
                    }
                    .padding(.horizontal, 14)
                    LudoBoard(tokens: tokens, seats: seats, activeSeat: seat,
                              movable: rolled && !isAI(seat) && !busy ? Set(options) : []) { i in Task { await move(i) } }
                        .padding(.horizontal, 8)
                    Text(message).font(.subheadline.weight(.semibold)).foregroundStyle(Self.colors[seat])
                        .frame(height: 20).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 20) {
                        DieView(value: die, rolling: rolling, tint: Self.colors[seat])
                        GradientButton(title: isAI(seat) ? "\(name(seat)) joue…" : rolled ? "Touchez un pion" : "Lancer le dé",
                                       enabled: !busy && !rolled && !isAI(seat) && winner == nil) { Task { await roll() } }
                    }
                    .padding(.horizontal, 24)
                    Spacer(minLength: 0)
                }
                .padding(.top, 10)
                if let winner {
                    GameOverCard(title: vsAI && winner == seats[0] ? "Victoire !" : "\(name(winner)) gagne !",
                                 subtitle: "Les 4 pions sont arrivés", kind: .ludo, onReplay: start)
                }
            }
        }
        .onAppear { start() }
        .onDisappear { epoch += 1 }
    }

    // MARK: Turn logic

    private func start() {
        epoch += 1
        tokens = Array(repeating: Array(repeating: -1, count: 4), count: 4)
        turnIndex = 0
        rolled = false
        busy = false
        options = []
        winner = nil
        message = vsAI ? "À vous : faites un 6 pour sortir un pion" : "\(name(seats[0])) commence"
    }

    private func roll() async {
        guard !rolled, !busy, winner == nil else { return }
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
        options = LudoRules.movable(tokens, seat: seat, roll: die)
        if options.isEmpty {
            message = "\(name(seat)) ne peut pas bouger"
            try? await Task.sleep(for: .milliseconds(800))
            guard e == epoch else { return }
            busy = false
            await nextTurn(bonus: false)
            return
        }
        rolled = true
        busy = false
        if isAI(seat) {
            try? await Task.sleep(for: .milliseconds(450))
            guard e == epoch else { return }
            if let pick = LudoRules.aiChoice(tokens, seats: seats, seat: seat, roll: die, difficulty: launch.difficulty) {
                await move(pick)
            }
        } else if options.count == 1 {
            try? await Task.sleep(for: .milliseconds(250))
            guard e == epoch else { return }
            await move(options[0])
        } else {
            message = "\(name(seat)) : choisissez un pion"
        }
    }

    private func move(_ i: Int) async {
        guard rolled, !busy, options.contains(i), let to = LudoRules.target(tokens[seat][i], roll: die) else { return }
        let e = epoch
        busy = true
        rolled = false
        options = []
        GameFeedback.soft()
        let from = tokens[seat][i]
        if from == -1 {
            tokens[seat][i] = 0
        } else {
            for _ in 0..<(to - from) {
                tokens[seat][i] += 1
                GameSFX.shared.play(.hop)
                try? await Task.sleep(for: .milliseconds(110))
            guard e == epoch else { return }
            }
        }
        var bonus = die == 6
        let captured = LudoRules.captures(tokens, seats: seats, seat: seat, progress: to)
        for (s, k) in captured { tokens[s][k] = -1 }
        if !captured.isEmpty {
            bonus = true
            message = "\(name(seat)) capture un pion !"
            GameFeedback.capture()
        } else if to == 56 {
            bonus = true
            message = "\(name(seat)) ramène un pion à la maison !"
            GameFeedback.success()
        } else {
            message = die == 6 ? "Un 6 : \(name(seat)) rejoue" : ""
        }
        if tokens[seat].allSatisfy({ $0 == 56 }) {
            winner = seat
            if vsAI, seat == seats[0] { GameCenterManager.shared.reportWin(.ludo) }
            busy = false
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
            guard e == epoch else { return }
        busy = false
        await nextTurn(bonus: bonus)
    }

    private func nextTurn(bonus: Bool) async {
        guard winner == nil else { return }
        let e = epoch
        if !bonus { turnIndex = (turnIndex + 1) % seats.count }
        if isAI(seat) {
            try? await Task.sleep(for: .milliseconds(550))
            guard e == epoch else { return }
            await roll()
        } else if !bonus {
            message = "Au tour de \(name(seat))"
        }
    }
}

/// 15×15 Ludo board with every seat's tokens. Shared by the local and online games.
struct LudoBoard: View {
    let tokens: [[Int]]
    let seats: [Int]
    let activeSeat: Int
    /// Token indices of `activeSeat` the local user may move now.
    let movable: Set<Int>
    let onTap: (Int) -> Void

    // MARK: Board

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 15
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    func rect(_ x: Int, _ y: Int) -> CGRect { CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s) }
                    for seatIdx in 0..<4 {
                        let o = LudoRules.baseOrigin(seatIdx)
                        let r = CGRect(x: CGFloat(o.x) * s, y: CGFloat(o.y) * s, width: 6 * s, height: 6 * s).insetBy(dx: 2, dy: 2)
                        let c = LudoGameView.colors[seatIdx]
                        let on = seats.contains(seatIdx)
                        let base = Path(roundedRect: r, cornerRadius: s * 0.6)
                        ctx.fill(base, with: .linearGradient(Gradient(colors: [c.opacity(on ? 0.42 : 0.1), c.opacity(on ? 0.16 : 0.04)]),
                                                             startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)))
                        ctx.stroke(base, with: .linearGradient(Gradient(colors: [.white.opacity(0.45), c.opacity(0.7), .black.opacity(0.5)]),
                                                               startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.maxY)), lineWidth: 1.6)
                        // Recessed yard where the tokens wait.
                        let yard = r.insetBy(dx: s * 0.9, dy: s * 0.9)
                        ctx.fill(Path(roundedRect: yard, cornerRadius: s * 0.4), with: .color(Color.black.opacity(0.45)))
                        ctx.stroke(Path(roundedRect: yard, cornerRadius: s * 0.4),
                                   with: .linearGradient(Gradient(colors: [.black.opacity(0.7), .white.opacity(0.25)]),
                                                         startPoint: CGPoint(x: yard.minX, y: yard.minY), endPoint: CGPoint(x: yard.minX, y: yard.maxY)), lineWidth: 1.2)
                        for k in 0..<4 {
                            let ctr = CGPoint(x: (CGFloat(o.x) + 2.2 + CGFloat(k % 2) * 1.6) * s, y: (CGFloat(o.y) + 2.2 + CGFloat(k / 2) * 1.6) * s)
                            let well = CGRect(x: ctr.x - s * 0.42, y: ctr.y - s * 0.42, width: s * 0.84, height: s * 0.84)
                            ctx.fill(Path(ellipseIn: well), with: .color(c.opacity(0.18)))
                            ctx.stroke(Path(ellipseIn: well), with: .color(c.opacity(0.55)), lineWidth: 1)
                        }
                        for k in 1...5 {
                            let hr = rect(LudoRules.home(seatIdx, k).x, LudoRules.home(seatIdx, k).y).insetBy(dx: 1, dy: 1)
                            ctx.fill(Path(roundedRect: hr, cornerRadius: s * 0.15),
                                     with: .linearGradient(Gradient(colors: [c.opacity(0.75), c.opacity(0.4)]), startPoint: CGPoint(x: hr.minX, y: hr.minY), endPoint: CGPoint(x: hr.minX, y: hr.maxY)))
                        }
                    }
                    for (i, p) in LudoRules.track.enumerated() {
                        let r = rect(p.x, p.y).insetBy(dx: 1, dy: 1)
                        let tile = Path(roundedRect: r, cornerRadius: s * 0.15)
                        if let seatIdx = LudoRules.starts.firstIndex(of: i) {
                            ctx.fill(tile, with: .color(LudoGameView.colors[seatIdx].opacity(0.7)))
                        } else {
                            ctx.fill(tile, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.06)]),
                                                                 startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.maxY)))
                        }
                        // Bevel: lit top edge, shaded bottom edge.
                        var hi = Path(); hi.move(to: CGPoint(x: r.minX + 2, y: r.minY + 0.6)); hi.addLine(to: CGPoint(x: r.maxX - 2, y: r.minY + 0.6))
                        ctx.stroke(hi, with: .color(.white.opacity(0.3)), lineWidth: 1)
                        var lo = Path(); lo.move(to: CGPoint(x: r.minX + 2, y: r.maxY - 0.6)); lo.addLine(to: CGPoint(x: r.maxX - 2, y: r.maxY - 0.6))
                        ctx.stroke(lo, with: .color(.black.opacity(0.45)), lineWidth: 1)
                        if LudoRules.safe.contains(i) {
                            ctx.draw(Text(Image(systemName: "star.fill")).font(.system(size: s * 0.45)).foregroundStyle(.white.opacity(0.7)),
                                     at: CGPoint(x: r.midX, y: r.midY))
                        }
                    }
                    let center = CGPoint(x: 7.5 * s, y: 7.5 * s)
                    let corners = [CGPoint(x: 6 * s, y: 6 * s), CGPoint(x: 9 * s, y: 6 * s), CGPoint(x: 9 * s, y: 9 * s), CGPoint(x: 6 * s, y: 9 * s)]
                    // Triangle i points to the seat whose home column ends there: left red, top green, right yellow, bottom blue.
                    let tri: [(Int, Int, Int)] = [(0, 3, 0), (0, 1, 1), (1, 2, 2), (2, 3, 3)]
                    for (a, b, seatIdx) in tri {
                        var p = Path()
                        p.move(to: corners[a]); p.addLine(to: corners[b]); p.addLine(to: center); p.closeSubpath()
                        ctx.fill(p, with: .linearGradient(Gradient(colors: [LudoGameView.colors[seatIdx].opacity(0.85), LudoGameView.colors[seatIdx].opacity(0.4)]),
                                                          startPoint: corners[a], endPoint: center))
                        ctx.stroke(p, with: .color(.black.opacity(0.35)), lineWidth: 1)
                    }
                    ctx.fill(Path(ellipseIn: CGRect(x: center.x - s * 0.35, y: center.y - s * 0.35, width: s * 0.7, height: s * 0.7)),
                             with: .radialGradient(Gradient(colors: [.white, Nova.amber.opacity(0.4)]), center: center, startRadius: 0, endRadius: s * 0.35))
                }
                GameGrain(opacity: 0.05).allowsHitTesting(false)
                ForEach(seats, id: \.self) { st in
                    tokenRow(seat: st, size: s)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: tokens)
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(6)
        .themedBoard(.ludo, radius: 18, depth: 8)
    }

    private func tokenCenter(seat st: Int, index i: Int, size s: CGFloat) -> CGPoint {
        let p = tokens[st][i]
        func center(_ c: LudoRules.P) -> CGPoint { CGPoint(x: (CGFloat(c.x) + 0.5) * s, y: (CGFloat(c.y) + 0.5) * s) }
        switch p {
        case -1:
            let o = LudoRules.baseOrigin(st)
            return CGPoint(x: (CGFloat(o.x) + 2.2 + CGFloat(i % 2) * 1.6) * s, y: (CGFloat(o.y) + 2.2 + CGFloat(i / 2) * 1.6) * s)
        case 56:
            let dir: [CGPoint] = [CGPoint(x: -0.8, y: 0), CGPoint(x: 0, y: -0.8), CGPoint(x: 0.8, y: 0), CGPoint(x: 0, y: 0.8)]
            return CGPoint(x: (7.5 + dir[st].x + CGFloat(i % 2) * 0.25 - 0.12) * s, y: (7.5 + dir[st].y + CGFloat(i / 2) * 0.25 - 0.12) * s)
        case 51...55:
            return center(LudoRules.home(st, p - 50))
        default:
            var c = center(LudoRules.track[LudoRules.absolute(st, p) ?? 0])
            // Spread tokens sharing a cell.
            let same = seats.flatMap { o in (0..<4).map { (o, $0) } }
                .filter { LudoRules.absolute($0.0, tokens[$0.0][$0.1]) == LudoRules.absolute(st, p) }
            if same.count > 1, let k = same.firstIndex(where: { $0.0 == st && $0.1 == i }) {
                c.x += (CGFloat(k % 2) - 0.5) * s * 0.35
                c.y += (CGFloat(k / 2) - 0.5) * s * 0.35
            }
            return c
        }
    }

    /// Pions d'un siège. Extrait du `ForEach` imbriqué : en ligne, l'inférence de type
    /// dépassait ce que le compilateur accepte (« result builder » signalé sur le `ForEach`).
    @ViewBuilder
    private func tokenRow(seat st: Int, size s: CGFloat) -> some View {
        ForEach(0..<4, id: \.self) { i in
            tokenView(seat: st, index: i, size: s)
        }
    }

    private func tokenView(seat st: Int, index i: Int, size s: CGFloat) -> some View {
        let canMove = st == activeSeat && movable.contains(i)
        let c = tokenCenter(seat: st, index: i, size: s)
        return Button {
            onTap(i)
        } label: {
            PawnPiece(color: LudoGameView.colors[st], size: s * 0.95)
                .hop(on: tokens[st][i], height: s * 0.7)
                .overlay(alignment: .bottom) {
                    if canMove {
                        Ellipse().strokeBorder(Color.white, lineWidth: 2)
                            .frame(width: s * 0.9, height: s * 0.36)
                            .shadow(color: LudoGameView.colors[st], radius: 6)
                            .offset(y: s * 0.12)
                            .winPulse(true, color: LudoGameView.colors[st])
                    }
                }
                .offset(y: -s * 0.22)
                .scaleEffect(canMove ? 1.1 : 1)
                .frame(width: s * 1.2, height: s * 1.2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canMove)
        .position(c)
        .zIndex(canMove ? 2 : 1)
        .accessibilityLabel("Pion \(LudoGameView.names[st]) \(i + 1)")
    }

}
