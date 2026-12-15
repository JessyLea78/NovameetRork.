import SwiftUI

enum RPSPick: String, CaseIterable, Hashable {
    case rock, paper, scissors

    var title: String {
        switch self {
        case .rock: "Pierre"
        case .paper: "Feuille"
        case .scissors: "Ciseaux"
        }
    }

    var emoji: String {
        switch self {
        case .rock: "✊"
        case .paper: "✋"
        case .scissors: "✌️"
        }
    }

    var beats: RPSPick {
        switch self {
        case .rock: .scissors
        case .paper: .rock
        case .scissors: .paper
        }
    }

    /// The pick that beats this one.
    var loser: RPSPick { RPSPick.allCases.first { $0.beats == self }! }

    var color: Color {
        switch self {
        case .rock: Nova.cyan
        case .paper: Nova.violet
        case .scissors: Nova.pink
        }
    }
}

struct RPSHand: View {
    let pick: RPSPick
    var size: CGFloat = 64
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        let d = size * 1.6
        ZStack {
            // Coin edge (thickness).
            Circle().fill(LinearGradient(colors: [pick.color.mix(with: .black, by: 0.4), pick.color.mix(with: .black, by: 0.8)], startPoint: .top, endPoint: .bottom))
                .offset(y: size * 0.1)
            // Domed face with a recessed centre.
            Circle().fill(RadialGradient(colors: [pick.color.mix(with: .white, by: 0.35), pick.color, pick.color.mix(with: .black, by: 0.45)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6))
            Circle().fill(RadialGradient(colors: [Nova.bg.opacity(0.75), Nova.bg.opacity(0.95)], center: .center, startRadius: 0, endRadius: d * 0.4))
                .padding(d * 0.1)
                .overlay(Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.7), .white.opacity(0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 2).padding(d * 0.1))
            Text(pick.emoji)
                .font(.system(size: size * 0.9))
                .shadow(color: .black.opacity(0.5), radius: 2, y: 3)
                .shadow(color: pick.color.opacity(0.7), radius: 8)
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
                .frame(width: d * 0.55, height: d * 0.22)
                .offset(y: -d * 0.34)
                .blendMode(.screen)
        }
        .frame(width: d, height: d)
        .shadow(color: pick.color.opacity(0.55), radius: 14)
        // « Pierre, feuille, ciseaux »: three shakes, then the hand slams down.
        .keyframeAnimator(initialValue: RPSShake(), trigger: revealed) { v, k in
            v.rotationEffect(.degrees(reduceMotion ? 0 : k.angle)).offset(y: reduceMotion ? 0 : k.y).scaleEffect(reduceMotion ? 1 : k.scale)
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                CubicKeyframe(-size * 0.35, duration: 0.1)
                CubicKeyframe(0, duration: 0.1)
                CubicKeyframe(-size * 0.35, duration: 0.1)
                CubicKeyframe(0, duration: 0.1)
                CubicKeyframe(-size * 0.35, duration: 0.1)
                CubicKeyframe(0, duration: 0.1)
                SpringKeyframe(0, duration: 0.3, spring: .bouncy)
            }
            KeyframeTrack(\.angle) {
                CubicKeyframe(-14, duration: 0.1)
                CubicKeyframe(6, duration: 0.1)
                CubicKeyframe(-14, duration: 0.1)
                CubicKeyframe(6, duration: 0.1)
                CubicKeyframe(-14, duration: 0.1)
                CubicKeyframe(6, duration: 0.1)
                SpringKeyframe(0, duration: 0.3, spring: .bouncy)
            }
            KeyframeTrack(\.scale) {
                LinearKeyframe(0.92, duration: 0.6)
                CubicKeyframe(1.18, duration: 0.1)
                SpringKeyframe(1, duration: 0.3, spring: .bouncy)
            }
        }
        .onAppear { revealed = true }
        // The hands collide at the end of the shake (slam + clash sound).
        .task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 60 : 650))
            GameSFX.shared.play(.clash)
            Haptics.tap()
        }
        .accessibilityLabel(pick.title)
    }
}

struct RPSShake {
    var y: CGFloat = 0
    var angle: Double = 0
    var scale: CGFloat = 1
}

struct RPSPicker: View {
    var enabled: Bool
    let onPick: (RPSPick) -> Void
    var body: some View {
        HStack(spacing: 14) {
            ForEach(RPSPick.allCases, id: \.self) { p in
                Button {
                    GameFeedback.tap()
                    onPick(p)
                } label: {
                    VStack(spacing: 6) {
                        Text(p.emoji).font(.system(size: 40))
                            .shadow(color: .black.opacity(0.45), radius: 2, y: 3)
                        Text(p.title).font(.caption.weight(.semibold)).foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity).frame(height: 104)
                }
                .buttonStyle(Key3DStyle(radius: 22, colors: [p.color.opacity(0.45), Color(red: 0.08, green: 0.1, blue: 0.2)], depth: 6, glow: enabled ? p.color : nil))
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.45)
            }
        }
    }
}

struct RPSGameView: View {
    let launch: GameLaunch
    @State private var score = [0, 0]
    @State private var round = 1
    @State private var myPick: RPSPick?
    @State private var theirPick: RPSPick?
    @State private var reveal = false
    @State private var pendingP1: RPSPick? // local 2 players: hidden pick of player 1
    @State private var history: [RPSPick] = [] // player picks, for the hard AI
    @State private var message = ""
    @State private var epoch = 0

    private var vsAI: Bool { launch.mode == .vsAI }
    private var finished: Bool { score.max() ?? 0 >= 3 }
    private var leftName: String { vsAI ? "Vous" : "Joueur 1" }
    private var rightName: String { vsAI ? "IA" : "Joueur 2" }

    var body: some View {
        GameScreen(title: "Pierre-Feuille-Ciseaux", kind: .rps, onRestart: reset) {
            ZStack {
                VStack(spacing: 22) {
                    HStack(spacing: 10) {
                        ScorePill(label: leftName, value: "\(score[0])")
                        ScorePill(label: "Manche", value: "\(round)")
                        ScorePill(label: rightName, value: "\(score[1])")
                    }
                    Text("Premier à 3 manches gagnées").font(.footnote).foregroundStyle(Nova.secondary)
                    Spacer(minLength: 0)
                    HStack(spacing: 24) {
                        handSlot(myPick)
                        Text("vs").font(.headline).foregroundStyle(Nova.secondary)
                        handSlot(theirPick)
                    }
                    Text(message).font(.title3.weight(.bold)).foregroundStyle(Nova.cyan).frame(height: 28)
                    Spacer(minLength: 0)
                    if !finished {
                        Text(prompt).font(.headline).foregroundStyle(.white)
                        RPSPicker(enabled: !reveal) { pick($0) }.padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 16)
                if finished {
                    GameOverCard(title: score[0] >= 3 ? (vsAI ? "Victoire !" : "Joueur 1 gagne !") : (vsAI ? "L'IA gagne" : "Joueur 2 gagne !"),
                                 subtitle: "\(score[0]) – \(score[1])", kind: .rps, onReplay: reset)
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: reveal)
            .animation(.easeOut, value: finished)
        }
    }

    private var prompt: String {
        if vsAI { return "Faites votre choix" }
        return pendingP1 == nil ? "Joueur 1, choisissez (cachez l'écran)" : "Joueur 2, à vous"
    }

    @ViewBuilder
    private func handSlot(_ p: RPSPick?) -> some View {
        if reveal, let p {
            RPSHand(pick: p, size: 54).transition(.scale(scale: 0.4).combined(with: .opacity))
        } else {
            Circle().fill(Color.white.opacity(0.05)).frame(width: 86, height: 86)
                .overlay(Image(systemName: "questionmark").font(.title.bold()).foregroundStyle(Nova.secondary))
        }
    }

    private func pick(_ p: RPSPick) {
        if vsAI {
            resolve(p, aiPick())
            history.append(p)
        } else if let first = pendingP1 {
            resolve(first, p)
            pendingP1 = nil
        } else {
            pendingP1 = p
            message = "Choix enregistré"
        }
    }

    private func aiPick() -> RPSPick {
        switch launch.difficulty {
        case .easy:
            return RPSPick.allCases.randomElement()!
        case .medium:
            // Slight tendency to counter the player's previous pick.
            if let lastPick = history.last, Double.random(in: 0...1) < 0.4 { return lastPick.loser }
            return RPSPick.allCases.randomElement()!
        case .hard:
            // Predict the player's most frequent pick over the last rounds, and counter it.
            let recent = history.suffix(8)
            guard recent.count >= 2, Double.random(in: 0...1) < 0.75 else { return RPSPick.allCases.randomElement()! }
            let counts = Dictionary(grouping: recent, by: { $0 }).mapValues(\.count)
            let predicted = counts.max { $0.value < $1.value }!.key
            return predicted.loser
        }
    }

    private func resolve(_ a: RPSPick, _ b: RPSPick) {
        myPick = a
        theirPick = b
        reveal = true
        if a == b {
            message = "Égalité"
            GameFeedback.soft()
        } else if a.beats == b {
            score[0] += 1
            message = vsAI ? "Manche gagnée" : "Point pour Joueur 1"
            GameFeedback.success()
        } else {
            score[1] += 1
            message = vsAI ? "Manche perdue" : "Point pour Joueur 2"
            if vsAI { GameFeedback.error() } else { GameFeedback.success() }
        }
        if vsAI, score[0] >= 3 { GameCenterManager.shared.reportWin(.rps) }
        let e = epoch
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            guard e == epoch else { return }
            guard !finished else { return }
            reveal = false
            round += 1
            message = ""
        }
    }

    private func reset() {
        epoch += 1
        score = [0, 0]
        round = 1
        reveal = false
        myPick = nil
        theirPick = nil
        pendingP1 = nil
        history = []
        message = ""
    }
}
