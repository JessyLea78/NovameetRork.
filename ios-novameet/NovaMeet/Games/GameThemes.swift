import SwiftUI

// MARK: - Per-game identity (Mission B)
//
// Every NovaGames board gets its own material, palette and end-card identity.
// Rendering only: themes never carry rules, scores or networking state, so the
// same board view keeps working unchanged in solo, local and online play.

/// Physical material drawn on a board (all procedural — no external images).
enum GameMaterial: String, Hashable {
    case bois = "Bois verni"          // checkers: warm wood, dark grain
    case feutre = "Feutre de table"   // card games / dominoes: casino felt
    case verreNeon = "Verre néon"     // morpion / puissance 4: tinted acrylic
    case ceramique = "Céramique"      // 2048: warm stone tiles
    case papier = "Papier"            // pendu / petit bac: notebook paper
    case velours = "Velours"          // memory / quiz: deep velvet studio
    case jungle = "Parcours jungle"   // serpents & échelles: leafy path
    case arene = "Arène néon"         // snake: glowing grid arena
    case plastique = "Plastique laqué" // ludo / nova color: glossy toy plastic
    case ardoise = "Ardoise"          // pendu gallows backdrop variant
}

/// One game's visual identity: palette, board fill, material and end-card mark.
struct GameTheme: Hashable {
    let kind: GameKind
    let material: GameMaterial
    let primary: Color
    let accent: Color
    /// Top → bottom board gradient (kept dark so white/pale pieces stay readable).
    let boardFill: [Color]
    /// Icon shown on the end-of-game card.
    let endIcon: String

    var boardTint: Color { primary }
    var glow: Color { accent }
    var titleGradient: LinearGradient {
        LinearGradient(colors: [primary, accent], startPoint: .leading, endPoint: .trailing)
    }
    var confettiColors: [Color] { [primary, accent, Nova.amber, .white] }
}

extension GameKind {
    /// The game's own theme. Colours stay inside the NovaMeet night palette
    /// (cyan/blue/violet/pink/amber/mint) but each board combines them differently.
    var theme: GameTheme {
        switch self {
        case .snake:
            GameTheme(kind: self, material: .arene, primary: Nova.cyan,
                      accent: Color(red: 0.2, green: 0.95, blue: 0.6),
                      boardFill: [Color(red: 0.02, green: 0.09, blue: 0.11), Color(red: 0.02, green: 0.04, blue: 0.08)],
                      endIcon: "bolt.fill")
        case .tictactoe:
            GameTheme(kind: self, material: .verreNeon, primary: Nova.blue, accent: Nova.cyan,
                      boardFill: [Color(red: 0.05, green: 0.09, blue: 0.22), Color(red: 0.04, green: 0.05, blue: 0.13)],
                      endIcon: "number")
        case .quiz:
            GameTheme(kind: self, material: .velours, primary: Nova.violet, accent: Nova.pink,
                      boardFill: [Color(red: 0.1, green: 0.05, blue: 0.2), Color(red: 0.06, green: 0.04, blue: 0.13)],
                      endIcon: "questionmark.bubble.fill")
        case .memory:
            GameTheme(kind: self, material: .velours, primary: Nova.pink, accent: Nova.violet,
                      boardFill: [Color(red: 0.13, green: 0.05, blue: 0.19), Color(red: 0.07, green: 0.04, blue: 0.13)],
                      endIcon: "sparkles")
        case .connect4:
            GameTheme(kind: self, material: .verreNeon, primary: Nova.blue, accent: Nova.cyan,
                      boardFill: [Color(red: 0.04, green: 0.1, blue: 0.26), Color(red: 0.05, green: 0.05, blue: 0.16)],
                      endIcon: "circle.grid.3x3.fill")
        case .ludo:
            GameTheme(kind: self, material: .plastique, primary: Nova.amber, accent: Nova.pink,
                      boardFill: [Color(red: 0.14, green: 0.09, blue: 0.16), Color(red: 0.07, green: 0.05, blue: 0.12)],
                      endIcon: "die.face.5.fill")
        case .snakesLadders:
            GameTheme(kind: self, material: .jungle, primary: Color(red: 0.2, green: 0.95, blue: 0.6), accent: Nova.blue,
                      boardFill: [Color(red: 0.03, green: 0.12, blue: 0.1), Color(red: 0.03, green: 0.06, blue: 0.12)],
                      endIcon: "stairs")
        case .checkers:
            GameTheme(kind: self, material: .bois, primary: Nova.amber, accent: Nova.violet,
                      boardFill: [Color(red: 0.16, green: 0.1, blue: 0.07), Color(red: 0.09, green: 0.06, blue: 0.09)],
                      endIcon: "crown.fill")
        case .g2048:
            GameTheme(kind: self, material: .ceramique, primary: Color(red: 1, green: 0.72, blue: 0.25), accent: Nova.violet,
                      boardFill: [Color(red: 0.15, green: 0.11, blue: 0.14), Color(red: 0.08, green: 0.06, blue: 0.12)],
                      endIcon: "square.stack.3d.up.fill")
        case .rps:
            GameTheme(kind: self, material: .papier, primary: Nova.pink, accent: Nova.cyan,
                      boardFill: [Color(red: 0.12, green: 0.06, blue: 0.16), Color(red: 0.06, green: 0.07, blue: 0.15)],
                      endIcon: "hand.raised.fingers.spread.fill")
        case .hangman:
            GameTheme(kind: self, material: .ardoise, primary: Nova.amber, accent: Nova.pink,
                      boardFill: [Color(red: 0.09, green: 0.09, blue: 0.13), Color(red: 0.06, green: 0.06, blue: 0.11)],
                      endIcon: "character.textbox")
        case .petitBac:
            GameTheme(kind: self, material: .papier, primary: Nova.mint, accent: Nova.cyan,
                      boardFill: [Color(red: 0.04, green: 0.12, blue: 0.13), Color(red: 0.04, green: 0.07, blue: 0.13)],
                      endIcon: "list.bullet.rectangle.portrait.fill")
        case .dominoes:
            GameTheme(kind: self, material: .feutre, primary: Nova.amber, accent: Nova.blue,
                      boardFill: [Color(red: 0.03, green: 0.11, blue: 0.1), Color(red: 0.03, green: 0.07, blue: 0.12)],
                      endIcon: "rectangle.split.2x1.fill")
        case .crazyEights:
            GameTheme(kind: self, material: .feutre, primary: Nova.cyan, accent: Nova.pink,
                      boardFill: [Color(red: 0.03, green: 0.1, blue: 0.13), Color(red: 0.05, green: 0.05, blue: 0.13)],
                      endIcon: "suit.club.fill")
        case .novaColor:
            GameTheme(kind: self, material: .verreNeon, primary: Nova.pink, accent: Nova.amber,
                      boardFill: [Color(red: 0.13, green: 0.06, blue: 0.16), Color(red: 0.06, green: 0.05, blue: 0.13)],
                      endIcon: "rectangle.on.rectangle.angled.fill")
        }
    }
}

// MARK: - Procedural material textures (Canvas, drawn once, clipped by the board)

/// Texture for a game's material: wood grain, felt fibres, neon grid, paper ruling…
/// Deterministic pseudo-random so the pattern is stable between redraws.
struct GameMaterialTexture: View {
    let material: GameMaterial
    var opacity: Double = 0.5

    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 0x2545_F491_4F6C_DD1D
            func next() -> CGFloat {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return CGFloat((seed >> 33) % 10_000) / 10_000
            }
            switch material {
            case .bois:
                // Long wavy grain lines with a few darker streaks.
                var light = Path(), dark = Path()
                for row in stride(from: 4.0, through: size.height, by: 9.0) {
                    let wobble = next() * 3
                    let drift = (next() - 0.5) * 7
                    let p = Path { p in
                        p.move(to: CGPoint(x: 0, y: row + wobble))
                        p.addCurve(to: CGPoint(x: size.width * 0.55, y: row + drift),
                                   control1: CGPoint(x: size.width * 0.25, y: row - wobble * 2),
                                   control2: CGPoint(x: size.width * 0.4, y: row + wobble))
                        p.addCurve(to: CGPoint(x: size.width, y: row + wobble * 0.5),
                                   control1: CGPoint(x: size.width * 0.75, y: row - drift),
                                   control2: CGPoint(x: size.width * 0.9, y: row + wobble))
                    }
                    if row / 9 < 3 || next() < 0.18 { dark.addPath(p) } else { light.addPath(p) }
                }
                ctx.stroke(light, with: .color(Color(red: 0.95, green: 0.75, blue: 0.45).opacity(0.1 * opacity)), lineWidth: 1.4)
                ctx.stroke(dark, with: .color(Color(red: 0.2, green: 0.1, blue: 0.04).opacity(0.35 * opacity)), lineWidth: 2)
            case .feutre, .velours:
                // Short fibre strokes; velvet adds long vertical sheen streaks.
                var fibres = Path()
                let count = material == .feutre ? 900 : 500
                for _ in 0..<count {
                    let x = next() * size.width, y = next() * size.height
                    let len = material == .feutre ? 2 + next() * 4 : 8 + next() * 22
                    let a = material == .feutre ? next() * .pi : .pi / 2 + (next() - 0.5) * 0.5
                    fibres.move(to: CGPoint(x: x, y: y))
                    fibres.addLine(to: CGPoint(x: x + cos(a) * len, y: y + sin(a) * len))
                }
                ctx.stroke(fibres, with: .color(.white.opacity(material == .feutre ? 0.05 * opacity : 0.045 * opacity)), lineWidth: 1)
                if material == .velours {
                    var streaks = Path()
                    for _ in 0..<26 {
                        let x = next() * size.width
                        streaks.move(to: CGPoint(x: x, y: 0)); streaks.addLine(to: CGPoint(x: x + (next() - 0.5) * 18, y: size.height))
                    }
                    ctx.stroke(streaks, with: .color(.white.opacity(0.03 * opacity)), lineWidth: 5)
                }
            case .verreNeon, .arene:
                var grid = Path()
                let step: CGFloat = material == .arene ? 22 : 30
                var x: CGFloat = step
                while x < size.width { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                var y: CGFloat = step
                while y < size.height { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                ctx.stroke(grid, with: .color(.white.opacity((material == .arene ? 0.16 : 0.07) * opacity)), lineWidth: 1)
            case .papier:
                // Ruled notebook lines + a faint margin rule.
                var lines = Path()
                var y: CGFloat = 14
                while y < size.height { lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y)); y += 18 }
                ctx.stroke(lines, with: .color(.white.opacity(0.07 * opacity)), lineWidth: 1)
                ctx.stroke(Path(CGRect(x: 26, y: 0, width: 1, height: size.height)),
                           with: .color(Nova.pink.opacity(0.25 * opacity)), lineWidth: 1.2)
            case .ceramique:
                // Stone speckles + a soft glaze band.
                var dots = Path()
                for _ in 0..<420 {
                    let s: CGFloat = 1 + next() * 1.6
                    dots.addEllipse(in: CGRect(x: next() * size.width, y: next() * size.height, width: s, height: s))
                }
                ctx.fill(dots, with: .color(.white.opacity(0.08 * opacity)))
                ctx.fill(Path(CGRect(x: 0, y: size.height * 0.18, width: size.width, height: size.height * 0.3)),
                         with: .linearGradient(Gradient(colors: [.white.opacity(0.05 * opacity), .clear]),
                                               startPoint: CGPoint(x: 0, y: size.height * 0.18),
                                               endPoint: CGPoint(x: 0, y: size.height * 0.48)))
            case .jungle:
                // Leaf specks and wandering path curves.
                var leaves = Path()
                for _ in 0..<90 {
                    let x = next() * size.width, y = next() * size.height, r = 2 + next() * 4
                    leaves.addEllipse(in: CGRect(x: x, y: y, width: r * 1.8, height: r))
                }
                ctx.fill(leaves, with: .color(Color(red: 0.2, green: 0.95, blue: 0.6).opacity(0.1 * opacity)))
                var vine = Path()
                vine.move(to: CGPoint(x: 0, y: size.height * 0.7))
                vine.addCurve(to: CGPoint(x: size.width, y: size.height * 0.3),
                              control1: CGPoint(x: size.width * 0.3, y: size.height * 0.9),
                              control2: CGPoint(x: size.width * 0.65, y: size.height * 0.1))
                ctx.stroke(vine, with: .color(.white.opacity(0.08 * opacity)), lineWidth: 2)
            case .plastique:
                // Glossy diagonal sheen bands (toy lacquer), no grain.
                var bands = Path()
                for i in -2...5 {
                    let x = CGFloat(i) * size.width * 0.22
                    bands.move(to: CGPoint(x: x, y: size.height)); bands.addLine(to: CGPoint(x: x + size.height * 0.5, y: 0))
                }
                ctx.stroke(bands, with: .color(.white.opacity(0.05 * opacity)), lineWidth: size.width * 0.06)
            case .ardoise:
                // Chalk smudges: soft short strokes, low contrast.
                var chalk = Path()
                for _ in 0..<240 {
                    let x = next() * size.width, y = next() * size.height
                    chalk.move(to: CGPoint(x: x, y: y))
                    chalk.addLine(to: CGPoint(x: x + 6 + next() * 18, y: y + (next() - 0.5) * 4))
                }
                ctx.stroke(chalk, with: .color(.white.opacity(0.06 * opacity)), lineWidth: 1.6)
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Circular countdown (Quiz, Petit Bac)

/// Ring countdown with the remaining seconds in the centre.
/// Frozen (no pulse) when Reduce Motion is on; colour turns to the accent under 5 s.
struct CircularCountdown: View {
    let fraction: Double          // 0…1 remaining
    let seconds: Int
    var tint: Color
    var size: CGFloat = 54
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let urgent = fraction < 5.0 / 15.0 && seconds < 5
        ZStack {
            Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: size * 0.11)
            Circle()
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(urgent ? Nova.pink : tint, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: (urgent ? Nova.pink : tint).opacity(0.7), radius: reduceMotion ? 0 : 5)
            Text("\(max(0, seconds))")
                .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .linear(duration: 0.15), value: fraction)
        .accessibilityLabel("Temps restant : \(max(0, seconds)) secondes")
    }
}
