import SwiftUI

// MARK: - Shared pieces

/// Neon gallows drawn in six steps (head, body, arms, legs).
struct GallowsView: View {
    let errors: Int
    var tint: Color = Nova.amber
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draw: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            var frame = Path()
            frame.move(to: CGPoint(x: w * 0.12, y: h * 0.95)); frame.addLine(to: CGPoint(x: w * 0.6, y: h * 0.95))
            frame.move(to: CGPoint(x: w * 0.26, y: h * 0.95)); frame.addLine(to: CGPoint(x: w * 0.26, y: h * 0.05))
            frame.addLine(to: CGPoint(x: w * 0.68, y: h * 0.05)); frame.addLine(to: CGPoint(x: w * 0.68, y: h * 0.17))
            frame.move(to: CGPoint(x: w * 0.26, y: h * 0.2)); frame.addLine(to: CGPoint(x: w * 0.4, y: h * 0.05))
            // Raised beams: cast shadow, dark body, coloured face and a lit edge.
            var shadow = ctx
            shadow.translateBy(x: 3, y: 5)
            shadow.addFilter(.blur(radius: 3))
            shadow.stroke(frame, with: .color(.black.opacity(0.7)), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            ctx.stroke(frame, with: .color(Color(red: 0.08, green: 0.14, blue: 0.4)), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            var glow = ctx
            glow.addFilter(.shadow(color: Nova.blue.opacity(0.9), radius: 6))
            glow.stroke(frame, with: .linearGradient(Gradient(colors: [Nova.cyan, Nova.blue]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            var edge = ctx
            edge.translateBy(x: -1, y: -1.2)
            edge.stroke(frame, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            // Rope.
            var rope = Path()
            rope.move(to: CGPoint(x: w * 0.68, y: h * 0.05)); rope.addLine(to: CGPoint(x: w * 0.68, y: h * 0.17))
            ctx.stroke(rope, with: .color(Nova.amber.opacity(0.9)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [3, 2]))

            let cx = w * 0.68, headR = h * 0.08, top = h * 0.17
            let neck = top + headR * 2
            var parts: [Path] = []
            parts.append(Path(ellipseIn: CGRect(x: cx - headR, y: top, width: headR * 2, height: headR * 2)))
            parts.append(Path { p in p.move(to: CGPoint(x: cx, y: neck)); p.addLine(to: CGPoint(x: cx, y: h * 0.62)) })
            parts.append(Path { p in p.move(to: CGPoint(x: cx, y: neck + h * 0.06)); p.addLine(to: CGPoint(x: cx - w * 0.12, y: h * 0.5)) })
            parts.append(Path { p in p.move(to: CGPoint(x: cx, y: neck + h * 0.06)); p.addLine(to: CGPoint(x: cx + w * 0.12, y: h * 0.5)) })
            parts.append(Path { p in p.move(to: CGPoint(x: cx, y: h * 0.62)); p.addLine(to: CGPoint(x: cx - w * 0.1, y: h * 0.84)) })
            parts.append(Path { p in p.move(to: CGPoint(x: cx, y: h * 0.62)); p.addLine(to: CGPoint(x: cx + w * 0.1, y: h * 0.84)) })
            let color = errors >= HangmanRules.maxErrors ? Nova.danger : tint
            var sh = ctx
            sh.translateBy(x: 3, y: 5)
            sh.addFilter(.blur(radius: 3))
            var g = ctx
            g.addFilter(.shadow(color: color, radius: 8))
            for (i, p) in parts.enumerated() where i < errors {
                sh.stroke(p, with: .color(.black.opacity(0.6)), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                g.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                ctx.stroke(p, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: errors)
        // Progressive trace: the newest body part is re-drawn stroke by stroke on top.
        .overlay {
            GeometryReader { geo in
                if errors > 0 {
                    HangmanPart(index: errors - 1)
                        .trim(from: 0, to: draw)
                        .stroke(errors >= HangmanRules.maxErrors ? Nova.danger : tint,
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        .shadow(color: errors >= HangmanRules.maxErrors ? Nova.danger : tint, radius: 7)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .allowsHitTesting(false)
        }
        .onChange(of: errors) { old, new in
            guard new > old else { return }
            GameFeedback.stroke()
            if reduceMotion { draw = 1 } else { draw = 0; withAnimation(.easeOut(duration: 0.4)) { draw = 1 } }
        }
        .accessibilityLabel("Potence : \(errors) erreurs sur \(HangmanRules.maxErrors)")
    }
}

/// One gallows body part (same coordinates as `GallowsView`'s Canvas), trim-animated.
private struct HangmanPart: Shape {
    let index: Int
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let cx = w * 0.68, headR = h * 0.08, top = h * 0.17
        let neck = top + headR * 2
        switch index {
        case 0: return Path(ellipseIn: CGRect(x: cx - headR, y: top, width: headR * 2, height: headR * 2))
        case 1: return Path { p in p.move(to: CGPoint(x: cx, y: neck)); p.addLine(to: CGPoint(x: cx, y: h * 0.62)) }
        case 2: return Path { p in p.move(to: CGPoint(x: cx, y: neck + h * 0.06)); p.addLine(to: CGPoint(x: cx - w * 0.12, y: h * 0.5)) }
        case 3: return Path { p in p.move(to: CGPoint(x: cx, y: neck + h * 0.06)); p.addLine(to: CGPoint(x: cx + w * 0.12, y: h * 0.5)) }
        case 4: return Path { p in p.move(to: CGPoint(x: cx, y: h * 0.62)); p.addLine(to: CGPoint(x: cx - w * 0.1, y: h * 0.84)) }
        default: return Path { p in p.move(to: CGPoint(x: cx, y: h * 0.62)); p.addLine(to: CGPoint(x: cx + w * 0.1, y: h * 0.84)) }
        }
    }
}

/// The word with blanks, one neon slot per letter.
struct HangmanWordView: View {
    let mask: String
    var revealed: String? = nil

    var body: some View {
        let words = (revealed.map(HangmanRules.word) ?? mask).split(separator: " ", omittingEmptySubsequences: false)
        let maskWords = mask.split(separator: " ", omittingEmptySubsequences: false)
        let longest = words.map(\.count).max() ?? 1
        let slot = min(34, max(18, 300 / CGFloat(max(longest, 1))))
        VStack(spacing: 8) {
            ForEach(Array(words.enumerated()), id: \.offset) { wi, w in
                HStack(spacing: 4) {
                    ForEach(Array(w.enumerated()), id: \.offset) { ci, c in
                        let hidden = wi < maskWords.count && ci < maskWords[wi].count
                            && Array(maskWords[wi])[ci] == "_"
                        VStack(spacing: 3) {
                            ZStack {
                                if c != "_" {
                                    Text(String(c))
                                        .font(.system(size: slot * 0.82, weight: .heavy, design: .rounded))
                                        .foregroundStyle(revealed != nil && hidden
                                                         ? AnyShapeStyle(Nova.pink)
                                                         : AnyShapeStyle(LinearGradient(colors: [.white, Color(red: 0.75, green: 0.85, blue: 1)], startPoint: .top, endPoint: .bottom)))
                                        .shadow(color: .black.opacity(0.6), radius: 0, y: 2)
                                        .shadow(color: (revealed != nil && hidden ? Nova.pink : Nova.cyan).opacity(0.6), radius: 6)
                                        .transition(.asymmetric(insertion: .dropIn(slot * 0.9).combined(with: .opacity), removal: .opacity))
                                }
                            }
                            .frame(width: slot, height: slot * 1.1)
                            if HangmanRules.isLetter(c) || c == "_" {
                                Capsule().fill(hidden ? Nova.amber.opacity(0.85) : Nova.cyan).frame(width: slot * 0.86, height: 3)
                                    .shadow(color: (hidden ? Nova.amber : Nova.cyan).opacity(0.7), radius: 3)
                            } else {
                                Color.clear.frame(width: slot * 0.86, height: 3)
                            }
                        }
                    }
                }
            }
        }
        .animation(.interpolatingSpring(stiffness: 220, damping: 12), value: mask)
        .accessibilityLabel(revealed ?? mask.replacingOccurrences(of: "_", with: " tiret "))
    }
}

/// A to Z keyboard. Hits turn mint, misses turn pink.
struct LetterKeyboard: View {
    let played: Set<Character>
    let hits: Set<Character>
    var enabled = true
    let onTap: (Character) -> Void

    private let rows = ["AZERTYUIOP", "QSDFGHJKLM", "WXCVBN"]

    var body: some View {
        VStack(spacing: 7) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(Array(row), id: \.self) { c in
                        let used = played.contains(c)
                        let hit = hits.contains(c)
                        Button { onTap(c) } label: {
                            Text(String(c))
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(used ? (hit ? Nova.bg : .white.opacity(0.5)) : .white)
                                .frame(maxWidth: 34).frame(height: 40)
                        }
                        .buttonStyle(Key3DStyle(radius: 9,
                                                colors: used ? (hit ? [Nova.mint, Nova.mint.mix(with: .black, by: 0.25)]
                                                                    : [Nova.pink.opacity(0.3), Nova.pink.opacity(0.12)])
                                                             : [Color(red: 0.2, green: 0.24, blue: 0.4), Color(red: 0.11, green: 0.13, blue: 0.25)],
                                                depth: used ? 1.5 : 4, glow: used && hit ? Nova.mint : nil))
                        .disabled(used || !enabled)
                        .accessibilityLabel("Lettre \(String(c))")
                    }
                }
            }
        }
        .opacity(enabled ? 1 : 0.55)
    }
}

// MARK: - Solo

struct HangmanGameView: View {
    let launch: GameLaunch

    @State private var pick: HangmanRules.Pick?
    @State private var guessed: Set<Character> = []
    @State private var errors = 0
    @State private var wordsDone = 0
    @State private var score = 0
    @State private var phase: Phase = .play
    @State private var avoid: Set<String> = []
    @State private var newBest = false
    @State private var shake = 0

    enum Phase { case play, won, lost }

    private var settings: GameSettings { launch.settings }
    private var mask: String { pick.map { HangmanRules.mask($0.word, guessed: guessed) } ?? "" }
    private var hits: Set<Character> { guessed.filter { pick?.word.contains($0) == true } }

    var body: some View {
        GameScreen(title: "Pendu", kind: .hangman, onRestart: restart) {
            ZStack {
                ScrollView {
                    VStack(spacing: 16) {
                        HStack(spacing: 10) {
                            ScorePill(label: "Score", value: "\(score)", highlight: phase == .won)
                            ScorePill(label: "Mots", value: "\(wordsDone)")
                            ScorePill(label: "Record", value: "\(max(ScoreStore.best(.hangman), score))")
                        }
                        if let pick {
                            Label(pick.label, systemImage: "tag.fill")
                                .font(.footnote.weight(.bold)).foregroundStyle(Nova.amber)
                                .padding(.horizontal, 12).frame(height: 30).glass(15)
                        }
                        GallowsView(errors: errors)
                            .frame(height: 170)
                            .modifier(ShakeEffect(shakes: CGFloat(shake)))
                        HangmanWordView(mask: mask, revealed: phase == .lost ? pick?.display : nil)
                            .padding(.horizontal, 8)
                        Text("\(HangmanRules.maxErrors - errors) vies restantes")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(errors >= 4 ? Nova.danger : Nova.secondary)
                        if phase == .won {
                            VStack(spacing: 10) {
                                Text("Bravo, +\(HangmanRules.points(errors: errors, first: false)) points")
                                    .font(.headline).foregroundStyle(Nova.mint)
                                GradientButton(title: "Mot suivant") { nextWord() }.padding(.horizontal, 40)
                            }
                            .transition(.scale.combined(with: .opacity))
                        } else {
                            LetterKeyboard(played: guessed, hits: hits, enabled: phase == .play) { guess($0) }
                                .padding(.horizontal, 6)
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                if phase == .lost {
                    GameOverCard(title: "Pendu !", subtitle: "Le mot était « \(pick?.display ?? "") » · \(wordsDone) mot\(wordsDone > 1 ? "s" : "") trouvé\(wordsDone > 1 ? "s" : "")",
                                 score: score, newBest: newBest, kind: .hangman, onReplay: restart)
                }
            }
            .animation(.easeOut(duration: 0.25), value: phase)
        }
        .onAppear { if pick == nil { restart() } }
    }

    private func restart() {
        score = 0
        wordsDone = 0
        avoid = []
        newBest = false
        nextWord()
    }

    private func nextWord() {
        guessed = []
        errors = 0
        pick = HangmanRules.pick(category: settings.hangmanCategory, difficulty: settings.hangmanDifficulty, avoid: avoid)
        if let pick { avoid.insert(pick.word) }
        phase = .play
    }

    private func guess(_ c: Character) {
        guard phase == .play, let pick, !guessed.contains(c) else { return }
        guessed.insert(c)
        if pick.word.contains(c) {
            GameFeedback.tap()
            if !HangmanRules.mask(pick.word, guessed: guessed).contains("_") {
                GameFeedback.success()
                GameCenterManager.shared.reportWin(.hangman)
                score += HangmanRules.points(errors: errors, first: false)
                wordsDone += 1
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { phase = .won }
            }
        } else {
            errors += 1
            GameFeedback.error()
            withAnimation(.linear(duration: 0.35)) { shake += 1 }
            if errors >= HangmanRules.maxErrors {
                newBest = ScoreStore.record(.hangman, score: score)
                phase = .lost
            }
        }
    }
}

struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(shakes * .pi * 4), y: 0))
    }
}

// MARK: - Online board

/// Everyone guesses the same word on their own gallows; the server keeps the word secret.
struct HangmanRoomBoard: View {
    let st: JSONValue
    let priv: JSONValue
    let mySeat: Int?
    let busy: Bool
    let name: (Int) -> String
    let color: (Int) -> Color
    let send: (JSONValue) async -> Void

    @State private var pending: Character?

    private var order: [Int] { st["order"].ints }
    private var round: Int { st["round_index"].int ?? 0 }
    private var privOK: Bool { priv["key"].string == "\(st["nonce"].string ?? ""):\(round)" }
    private var mine: JSONValue { mySeat.map { st["players"][seat: $0] } ?? .null }
    private var mask: String { privOK ? (priv["mask"].string ?? st["shape"].string ?? "") : (st["shape"].string ?? "") }
    private var guessed: Set<Character> { privOK ? Set(priv["guessed"].strings.compactMap(\.first)) : [] }
    private var hits: Set<Character> { guessed.filter { mask.contains($0) } }
    private var errors: Int { mine["errors"].int ?? 0 }
    private var done: Bool { mine["done"].bool }
    private var reveal: Bool { st["phase"].string == "reveal" }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label(st["category"].string ?? "", systemImage: "tag.fill")
                    .font(.footnote.weight(.bold)).foregroundStyle(Nova.amber)
                    .padding(.horizontal, 12).frame(height: 30).glass(15)
                Spacer()
                if !reveal, let deadline = parseRoomDate(st["deadline"].string) {
                    Countdown(until: deadline)
                }
            }
            HStack(alignment: .center, spacing: 12) {
                GallowsView(errors: errors).frame(width: 130, height: 130)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(order, id: \.self) { seat in
                        let p = st["players"][seat: seat]
                        HStack(spacing: 6) {
                            Circle().fill(color(seat)).frame(width: 8, height: 8)
                            Text(seat == mySeat ? "Vous" : name(seat)).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            Spacer(minLength: 4)
                            if p["solved"].bool {
                                Image(systemName: st["first"].int == seat ? "crown.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(st["first"].int == seat ? Nova.amber : Nova.mint)
                            } else if p["done"].bool {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.danger)
                            } else {
                                Text("\(p["found"].int ?? 0) l. · \(p["errors"].int ?? 0)/\(HangmanRules.maxErrors)")
                                    .font(.caption2.monospacedDigit()).foregroundStyle(Nova.secondary)
                            }
                        }
                    }
                }
                .padding(10)
                .glass(16)
            }
            HangmanWordView(mask: mask, revealed: reveal ? st["reveal"]["word"].string : nil)
            if reveal {
                Text("Mot \(round + 1)/\(st["rounds"].int ?? 1) terminé")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary)
            } else if done {
                Text(mine["solved"].bool ? "Trouvé ! En attente des autres…" : "Pendu… En attente des autres.")
                    .font(.footnote.weight(.semibold)).foregroundStyle(mine["solved"].bool ? Nova.mint : Nova.danger)
            } else {
                LetterKeyboard(played: guessed.union(pending.map { [$0] } ?? []), hits: hits, enabled: !busy && privOK && pending == nil) { c in
                    pending = c
                    Task {
                        await send(["type": "guess", "letter": .string(String(c))])
                        pending = nil
                    }
                }
            }
        }
        .onChange(of: errors) { old, new in if new > old { GameFeedback.error() } }
        .onChange(of: mine["solved"].bool) { _, solved in if solved { GameFeedback.success() } }
    }
}

/// Seconds left before a deadline, refreshed every second.
struct Countdown: View {
    let until: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = max(0, Int(until.timeIntervalSince(ctx.date).rounded(.up)))
            Label("\(left) s", systemImage: "timer")
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(left <= 10 ? Nova.danger : .white)
                .padding(.horizontal, 12).frame(height: 30).glass(15)
                .contentTransition(.numericText())
        }
    }
}
