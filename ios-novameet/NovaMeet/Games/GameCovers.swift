import SwiftUI

// MARK: - Mission D · NovaGames cover art
//
// One original, richly illustrated cover per game: procedural SwiftUI vector
// scenes (Canvas + layered gradients, contact shadows, bevels, specular
// highlights) in each game's own palette/material. Purely decorative and
// render-only — no rules, scores, sounds or networking live here.
//
// Cost: the scene is rasterised once with `drawingGroup()`. The only motion is
// a slow two-phase transform (foreground float + a few particle dots), never a
// per-frame TimelineView. With Reduce Motion on, everything is fully static.
// Every scene is laid out in fractions of the available size, so a cover
// stretches cleanly to any ratio (tile, banner, header, iPad).

/// Illustrated cover for one game.
struct GameCoverArt: View {
    let kind: GameKind
    /// Corner radius of the cover's own clipping. Callers that already clip
    /// (glass cards) can pass 0 and rely on their container.
    var radius: CGFloat = 18
    /// Subtle float + drifting particles. Ignored when Reduce Motion is on.
    var animated: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionOn: Bool { animated && !reduceMotion }

    var body: some View {
        let theme = kind.theme
        GeometryReader { geo in
            let u = min(geo.size.width, geo.size.height)
            ZStack {
                // Backdrop: the game's dark board fill, its primary glow, its material.
                LinearGradient(colors: theme.boardFill, startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [theme.primary.opacity(0.38), theme.accent.opacity(0.12), .clear],
                               center: UnitPoint(x: 0.28, y: 0.16), startRadius: 0, endRadius: u * 1.5)
                GameMaterialTexture(material: theme.material, opacity: 0.55)

                // The illustrated scene itself (rasterised once).
                Canvas { ctx, size in
                    var painter = CoverPainter(gc: ctx, size: size)
                    painter.draw(kind)
                }
                .drawingGroup()
                .modifier(CoverFloat(active: motionOn))

                if motionOn { particles(u: u) }

                // Final light pass: sheen on top, vignette at the bottom.
                LinearGradient(colors: [.white.opacity(0.09), .clear, .clear, .black.opacity(0.22)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.32), theme.primary.opacity(0.35), .black.opacity(0.45)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: 1.2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(true)
    }

}

// The particle layer above uses fractional positions through a GeometryReader
// wrapper so dots land correctly at any aspect ratio.
private extension GameCoverArt {
    func particles(u: CGFloat) -> some View {
        let spots: [(x: CGFloat, y: CGFloat, r: CGFloat, tint: Int)] = [
            (0.10, 0.22, 0.030, 0), (0.22, 0.72, 0.022, 1), (0.38, 0.12, 0.020, 0), (0.55, 0.82, 0.026, 1),
            (0.68, 0.18, 0.020, 1), (0.82, 0.66, 0.028, 0), (0.90, 0.30, 0.022, 1), (0.46, 0.56, 0.016, 0),
        ]
        return GeometryReader { geo in
            let uu = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach(Array(spots.enumerated()), id: \.offset) { _, s in
                    Circle()
                        .fill(s.tint == 0 ? kind.theme.accent.opacity(0.8) : Color.white.opacity(0.7))
                        .frame(width: max(2, uu * s.r), height: max(2, uu * s.r))
                        .position(x: s.x * geo.size.width, y: s.y * geo.size.height)
                }
            }
            .modifier(CoverParticleDrift(active: true))
        }
        .allowsHitTesting(false)
    }
}

/// Slow ±3 pt float of the scene layer over the static backdrop (parallax).
private struct CoverFloat: ViewModifier {
    var active: Bool
    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([false, true]) { view, lifted in
                view.offset(x: lifted ? 2.5 : -2.5, y: lifted ? -3 : 3)
            } animation: { _ in .easeInOut(duration: 2.8) }
        } else { content }
    }
}

/// Slow diagonal drift for the particle layer.
private struct CoverParticleDrift: ViewModifier {
    var active: Bool
    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([false, true]) { view, drifted in
                view.offset(x: drifted ? 5 : -5, y: drifted ? -6 : 6)
                    .opacity(drifted ? 0.75 : 1)
            } animation: { _ in .easeInOut(duration: 3.6) }
        } else { content }
    }
}

// MARK: - Canvas painter

private struct CoverPainter {
    var gc: GraphicsContext
    let size: CGSize
    var w: CGFloat { size.width }
    var h: CGFloat { size.height }
    var u: CGFloat { min(w, h) }

    func X(_ f: CGFloat) -> CGFloat { f * w }
    func Y(_ f: CGFloat) -> CGFloat { f * h }
    func P(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint { CGPoint(x: X(fx), y: Y(fy)) }

    // -- primitives ---------------------------------------------------------

    func rrect(_ r: CGRect, _ rad: CGFloat) -> Path { Path(roundedRect: r, cornerRadius: rad) }

    mutating func shadow(_ c: CGPoint, rx: CGFloat, ry: CGFloat, opacity: Double = 0.4) {
        for i in (0..<3).reversed() {
            let grow = 1 + CGFloat(i) * 0.18
            gc.fill(Path(ellipseIn: CGRect(x: c.x - rx * grow, y: c.y - ry * grow, width: rx * 2 * grow, height: ry * 2 * grow)),
                    with: .color(.black.opacity(opacity * (0.5 - Double(i) * 0.12))))
        }
    }

    /// Bevelled glossy tile: dark body below, diagonal gradient face, top sheen, lit border.
    mutating func tile(_ r: CGRect, rad: CGFloat, colors: [Color], depth: CGFloat? = nil) {
        let d = depth ?? u * 0.045
        let body = rrect(r.offsetBy(dx: 0, dy: d * 0.55), rad)
        gc.fill(body, with: .linearGradient(Gradient(colors: [colors.last ?? .black, .black.opacity(0.9)]),
                                            startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.maxY)))
        gc.fill(rrect(r, rad), with: .linearGradient(Gradient(colors: colors),
                                                     startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)))
        let sheen = r.insetBy(dx: 1.5, dy: 1.5)
        gc.fill(rrect(sheen, max(1, rad - 1.5)),
                with: .linearGradient(Gradient(colors: [.white.opacity(0.22), .clear]), startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.midY + rad)))
        gc.stroke(rrect(r, rad), with: .linearGradient(Gradient(colors: [.white.opacity(0.45), .white.opacity(0.06), .black.opacity(0.4)]),
                                                       startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)),
                  lineWidth: max(1, u * 0.009))
    }

    /// Glossy 2.5D token / orb with contact shadow, domed face and specular highlight.
    mutating func token(_ c: CGPoint, r: CGFloat, colors: [Color], crown: Bool = false) {
        shadow(CGPoint(x: c.x, y: c.y + r * 0.78), rx: r * 1.02, ry: r * 0.38, opacity: 0.42)
        let edge = r * 0.16
        gc.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r + edge, width: r * 2, height: r * 2)),
                with: .linearGradient(Gradient(colors: [colors.last ?? .black, .black]), startPoint: CGPoint(x: c.x, y: c.y), endPoint: CGPoint(x: c.x, y: c.y + r)))
        gc.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                with: .radialGradient(Gradient(colors: [colors.first?.mix(with: .white, by: 0.55) ?? .white, colors.first ?? .cyan, colors.last ?? .blue]),
                                      center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.35), startRadius: 0, endRadius: r * 1.5))
        gc.stroke(Path(ellipseIn: CGRect(x: c.x - r * 0.68, y: c.y - r * 0.68, width: r * 1.36, height: r * 1.36)),
                  with: .color(.black.opacity(0.18)), lineWidth: max(1, r * 0.07))
        gc.stroke(Path(ellipseIn: CGRect(x: c.x - r * 0.58, y: c.y - r * 0.58, width: r * 1.16, height: r * 1.16)),
                  with: .color(.white.opacity(0.3)), lineWidth: max(0.7, r * 0.03))
        // Crown (dame) drawn as a gold polygon.
        if crown {
            var p = Path()
            let pts: [(CGFloat, CGFloat)] = [(-0.52, -0.08), (-0.52, 0.34), (0.52, 0.34), (0.52, -0.08), (0.26, 0.08), (0, -0.34), (-0.26, 0.08)]
            p.move(to: CGPoint(x: c.x + pts[0].0 * r, y: c.y + pts[0].1 * r))
            for pt in pts.dropFirst() { p.addLine(to: CGPoint(x: c.x + pt.0 * r, y: c.y + pt.1 * r)) }
            p.closeSubpath()
            gc.fill(p, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.45), Nova.amber]),
                                             startPoint: CGPoint(x: c.x, y: c.y - r * 0.4), endPoint: CGPoint(x: c.x, y: c.y + r * 0.4)))
        }
        // Specular highlight.
        gc.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.55, y: c.y - r * 0.62, width: r * 0.62, height: r * 0.34)),
                with: .linearGradient(Gradient(colors: [.white.opacity(0.8), .white.opacity(0)]), startPoint: CGPoint(x: c.x, y: c.y - r * 0.62), endPoint: CGPoint(x: c.x, y: c.y - r * 0.28)))
    }

    func pipOffsets(_ v: Int) -> [CGPoint] {
        let a: CGFloat = 0.26
        switch v {
        case 1: return [CGPoint(x: 0, y: 0)]
        case 2: return [CGPoint(x: -a, y: -a), CGPoint(x: a, y: a)]
        case 3: return [CGPoint(x: -a, y: -a), CGPoint(x: 0, y: 0), CGPoint(x: a, y: a)]
        case 4: return [CGPoint(x: -a, y: -a), CGPoint(x: a, y: -a), CGPoint(x: -a, y: a), CGPoint(x: a, y: a)]
        case 5: return [CGPoint(x: -a, y: -a), CGPoint(x: a, y: -a), CGPoint(x: 0, y: 0), CGPoint(x: -a, y: a), CGPoint(x: a, y: a)]
        case 6: return [CGPoint(x: -a, y: -0.3), CGPoint(x: -a, y: 0), CGPoint(x: -a, y: 0.3),
                        CGPoint(x: a, y: -0.3), CGPoint(x: a, y: 0), CGPoint(x: a, y: 0.3)]
        default: return []
        }
    }

    /// Pips centred in `rect` (one half of a domino / one die face).
    mutating func pips(in rect: CGRect, value: Int, color: Color, radius: CGFloat) {
        for o in pipOffsets(value) {
            let c = CGPoint(x: rect.midX + o.x * rect.width, y: rect.midY + o.y * rect.height)
            gc.fill(Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(Gradient(colors: [color.mix(with: .white, by: 0.35), color]),
                                          center: CGPoint(x: c.x - radius * 0.3, y: c.y - radius * 0.3), startRadius: 0, endRadius: radius * 1.4))
        }
    }

    /// Rounded-square die with thickness, face pips and a tilt.
    mutating func die(center c: CGPoint, side s: CGFloat, value: Int, face: [Color], pip: Color, angle: Double) {
        let old = gc.transform
        gc.translateBy(x: c.x, y: c.y)
        gc.rotate(by: .degrees(angle))
        gc.translateBy(x: -c.x, y: -c.y)
        let r = CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)
        tile(r, rad: s * 0.22, colors: face, depth: s * 0.1)
        pips(in: r.insetBy(dx: s * 0.08, dy: s * 0.08), value: value, color: pip, radius: s * 0.085)
        gc.transform = old
    }

    /// Playing-card-like rounded rect, optionally tilted around its own centre.
    mutating func card(_ r: CGRect, colors: [Color], angle: Double = 0, face: Bool = true) {
        let old = gc.transform
        if angle != 0 {
            gc.translateBy(x: r.midX, y: r.midY)
            gc.rotate(by: .degrees(angle))
            gc.translateBy(x: -r.midX, y: -r.midY)
        }
        shadow(CGPoint(x: r.midX, y: r.maxY + u * 0.03), rx: r.width * 0.46, ry: u * 0.035, opacity: 0.35)
        tile(r, rad: u * 0.035, colors: colors)
        if !face {
            // Diamond-in-diamond back pattern (inset strokes stay inside the card).
            for inset in [0.10, 0.22] {
                let ir = r.insetBy(dx: r.width * inset, dy: r.height * inset)
                var p = Path()
                p.move(to: CGPoint(x: ir.midX, y: ir.minY))
                p.addLine(to: CGPoint(x: ir.maxX, y: ir.midY))
                p.addLine(to: CGPoint(x: ir.midX, y: ir.maxY))
                p.addLine(to: CGPoint(x: ir.minX, y: ir.midY))
                p.closeSubpath()
                gc.stroke(p, with: .color(.white.opacity(0.35)), lineWidth: max(1, u * 0.008))
            }
        }
        gc.transform = old
    }

    mutating func sparkle(_ c: CGPoint, r: CGFloat, color: Color, opacity: Double = 0.9) {
        var p = Path()
        let pts: [(CGFloat, CGFloat)] = [(0, -1), (0.16, -0.16), (1, 0), (0.16, 0.16), (0, 1), (-0.16, 0.16), (-1, 0), (-0.16, -0.16)]
        p.move(to: CGPoint(x: c.x + pts[0].0 * r, y: c.y + pts[0].1 * r))
        for pt in pts.dropFirst() { p.addLine(to: CGPoint(x: c.x + pt.0 * r, y: c.y + pt.1 * r)) }
        p.closeSubpath()
        gc.fill(p, with: .color(color.opacity(opacity)))
    }

    mutating func text(_ s: String, at p: CGPoint, size: CGFloat, color: Color) {
        gc.draw(Text(s).font(.system(size: size, weight: .heavy, design: .rounded)).foregroundStyle(color),
                at: p, anchor: .center)
    }

    mutating func stroke(_ path: Path, color: Color, width: CGFloat, cap: CGLineCap = .round) {
        gc.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round))
    }

    // -- scenes -------------------------------------------------------------

    mutating func draw(_ kind: GameKind) {
        switch kind {
        case .snake: snake()
        case .tictactoe: tictactoe()
        case .quiz: quiz()
        case .memory: memory()
        case .connect4: connect4()
        case .ludo: ludo()
        case .snakesLadders: snakesLadders()
        case .checkers: checkers()
        case .g2048: g2048()
        case .rps: rps()
        case .hangman: hangman()
        case .petitBac: petitBac()
        case .dominoes: dominoes()
        case .crazyEights: crazyEights()
        case .novaColor: novaColor()
        }
    }

    /// Snake: perspective neon floor, segmented glowing body, head and apple.
    mutating func snake() {
        let horizon = Y(0.60)
        var grid = Path()
        for i in -6...6 {
            grid.move(to: P(0.5, 0.60))
            grid.addLine(to: CGPoint(x: X(0.5) + CGFloat(i) * w * 0.24, y: h))
        }
        var y = horizon, step: CGFloat = u * 0.05
        while y < h { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y)); y += step; step *= 1.3 }
        stroke(grid, color: Nova.cyan.opacity(0.20), width: 1)

        // Body: fattening segment circles along an S, two glow passes.
        let pts = Array(zip([0.10, 0.22, 0.34, 0.47, 0.58, 0.67, 0.72, 0.70],
                            [0.72, 0.58, 0.64, 0.48, 0.55, 0.40, 0.34, 0.27])).map { P($0.0, $0.1) }
        for pass in [(0.30, 2.1), (0.5, 1.55)] {
            for (i, p) in pts.enumerated() {
                let r = u * 0.052 * (0.45 + Double(i) / Double(pts.count - 1) * 0.55) * pass.1
                gc.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(Color(red: 0.2, green: 0.95, blue: 0.6).opacity(pass.0)))
            }
        }
        for (i, p) in pts.enumerated() {
            let t = Double(i) / Double(pts.count - 1)
            let r = u * 0.052 * (0.45 + t * 0.55)
            let col = Nova.cyan.mix(with: Color(red: 0.2, green: 0.95, blue: 0.6), by: t)
            gc.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                    with: .radialGradient(Gradient(colors: [col.mix(with: .white, by: 0.45), col]),
                                          center: CGPoint(x: p.x - r * 0.3, y: p.y - r * 0.3), startRadius: 0, endRadius: r * 1.4))
        }
        // Head with eyes and tongue.
        let head = pts.last!
        let hr = u * 0.085
        gc.fill(Path(ellipseIn: CGRect(x: head.x - hr, y: head.y - hr * 0.8, width: hr * 2, height: hr * 1.6)),
                with: .radialGradient(Gradient(colors: [Color(red: 0.55, green: 1, blue: 0.78), Color(red: 0.2, green: 0.95, blue: 0.6)]),
                                      center: CGPoint(x: head.x - hr * 0.3, y: head.y - hr * 0.3), startRadius: 0, endRadius: hr * 1.5))
        for dx in [-0.35, 0.35] {
            gc.fill(Path(ellipseIn: CGRect(x: head.x + hr * dx - hr * 0.16, y: head.y - hr * 0.42, width: hr * 0.32, height: hr * 0.32)), with: .color(.white))
            gc.fill(Path(ellipseIn: CGRect(x: head.x + hr * dx - hr * 0.08, y: head.y - hr * 0.34, width: hr * 0.16, height: hr * 0.16)), with: .color(.black))
        }
        var tongue = Path()
        tongue.move(to: CGPoint(x: head.x + hr * 0.9, y: head.y + hr * 0.25))
        tongue.addLine(to: CGPoint(x: head.x + hr * 1.5, y: head.y + hr * 0.1))
        stroke(tongue, color: Nova.pink, width: max(1.5, u * 0.012))

        // Apple.
        let a = P(0.82, 0.24)
        shadow(CGPoint(x: a.x, y: a.y + u * 0.05), rx: u * 0.05, ry: u * 0.018, opacity: 0.35)
        token(a, r: u * 0.058, colors: [Color(red: 1, green: 0.3, blue: 0.5), Nova.pink])
        var leaf = Path()
        leaf.move(to: a)
        leaf.addCurve(to: CGPoint(x: a.x + u * 0.055, y: a.y - u * 0.045),
                      control1: CGPoint(x: a.x + u * 0.03, y: a.y - u * 0.07), control2: CGPoint(x: a.x + u * 0.06, y: a.y - u * 0.02))
        leaf.addCurve(to: a, control1: CGPoint(x: a.x + u * 0.02, y: a.y - u * 0.015), control2: CGPoint(x: a.x + u * 0.01, y: a.y - u * 0.03))
        gc.fill(leaf, with: .color(Color(red: 0.2, green: 0.95, blue: 0.6)))
        sparkle(P(0.16, 0.20), r: u * 0.035, color: .white, opacity: 0.7)
        sparkle(P(0.88, 0.62), r: u * 0.028, color: Nova.cyan, opacity: 0.8)
    }

    /// Morpion: tilted glass board, a glowing X and a pink ring.
    mutating func tictactoe() {
        let board = CGRect(x: X(0.20), y: Y(0.10), width: w * 0.60, height: h * 0.80)
        let old = gc.transform
        gc.translateBy(x: board.midX, y: board.midY)
        gc.rotate(by: .degrees(-5))
        gc.translateBy(x: -board.midX, y: -board.midY)
        tile(board, rad: u * 0.05, colors: [Nova.blue.opacity(0.85), Nova.violet.opacity(0.55)])
        var lines = Path()
        for f in [1.0 / 3, 2.0 / 3] {
            lines.move(to: CGPoint(x: board.minX + board.width * f, y: board.minY + 6))
            lines.addLine(to: CGPoint(x: board.minX + board.width * f, y: board.maxY - 6))
            lines.move(to: CGPoint(x: board.minX + 6, y: board.minY + board.height * f))
            lines.addLine(to: CGPoint(x: board.maxX - 6, y: board.minY + board.height * f))
        }
        stroke(lines, color: .white.opacity(0.28), width: max(1.5, u * 0.012))
        gc.transform = old

        func cell(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint { P(fx, fy) }
        // X (cyan, doubled for glow).
        let xc = cell(0.365, 0.30), xs = u * 0.085
        for (op, wd) in [(0.35, u * 0.075), (1.0, u * 0.042)] {
            var p = Path()
            p.move(to: CGPoint(x: xc.x - xs, y: xc.y - xs)); p.addLine(to: CGPoint(x: xc.x + xs, y: xc.y + xs))
            p.move(to: CGPoint(x: xc.x + xs, y: xc.y - xs)); p.addLine(to: CGPoint(x: xc.x - xs, y: xc.y + xs))
            stroke(p, color: Nova.cyan.opacity(op), width: wd)
        }
        // O (pink ring).
        let oc = cell(0.63, 0.565), orr = u * 0.095
        for (op, wd) in [(0.35, u * 0.065), (1.0, u * 0.036)] {
            gc.stroke(Path(ellipseIn: CGRect(x: oc.x - orr, y: oc.y - orr, width: orr * 2, height: orr * 2)),
                      with: .color(Nova.pink.opacity(op)), style: StrokeStyle(lineWidth: wd))
        }
        // Faint extra marks.
        let sc = cell(0.365, 0.70), ss = u * 0.05
        var p2 = Path()
        p2.move(to: CGPoint(x: sc.x - ss, y: sc.y - ss)); p2.addLine(to: CGPoint(x: sc.x + ss, y: sc.y + ss))
        p2.move(to: CGPoint(x: sc.x + ss, y: sc.y - ss)); p2.addLine(to: CGPoint(x: sc.x - ss, y: sc.y + ss))
        stroke(p2, color: .white.opacity(0.4), width: u * 0.026)
        let oc2 = cell(0.63, 0.30)
        gc.stroke(Path(ellipseIn: CGRect(x: oc2.x - u * 0.05, y: oc2.y - u * 0.05, width: u * 0.1, height: u * 0.1)),
                  with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: u * 0.02))
        sparkle(P(0.85, 0.16), r: u * 0.032, color: .white, opacity: 0.75)
    }

    /// Quiz: spotlight speech bubble with a giant "?", answer pills below.
    mutating func quiz() {
        sparkle(P(0.14, 0.16), r: u * 0.034, color: Nova.pink, opacity: 0.85)
        sparkle(P(0.87, 0.28), r: u * 0.028, color: .white, opacity: 0.8)
        sparkle(P(0.78, 0.72), r: u * 0.024, color: Nova.amber, opacity: 0.8)
        // Bubble.
        let b = CGRect(x: X(0.27), y: Y(0.10), width: w * 0.46, height: h * 0.48)
        shadow(CGPoint(x: b.midX, y: b.maxY + u * 0.07), rx: b.width * 0.42, ry: u * 0.04, opacity: 0.35)
        tile(b, rad: u * 0.07, colors: [Nova.violet, Nova.pink])
        var tail = Path()
        tail.move(to: CGPoint(x: b.minX + b.width * 0.3, y: b.maxY - 2))
        tail.addLine(to: CGPoint(x: b.minX + b.width * 0.42, y: b.maxY + u * 0.09))
        tail.addLine(to: CGPoint(x: b.minX + b.width * 0.52, y: b.maxY - 2))
        tail.closeSubpath()
        gc.fill(tail, with: .color(Nova.pink.mix(with: .black, by: 0.25)))
        text("?", at: CGPoint(x: b.midX, y: b.midY - u * 0.01), size: u * 0.36, color: .white)
        // Answer pills.
        let cols: [[Color]] = [[Nova.violet, Nova.pink], [Nova.cyan, Nova.blue], [Nova.amber, Nova.pink], [Nova.mint, Nova.cyan]]
        let letters = ["A", "B", "C", "D"]
        for i in 0..<4 {
            let px = X(0.06) + CGFloat(i) * w * 0.225
            let pr = CGRect(x: px, y: Y(0.76), width: w * 0.20, height: h * 0.13)
            tile(pr, rad: u * 0.045, colors: cols[i])
            text(letters[i], at: CGPoint(x: pr.midX, y: pr.midY), size: u * 0.085, color: .white)
        }
    }

    /// Memory: three backs in a row, two revealed faces (star & heart) in front.
    mutating func memory() {
        let backCols = [Nova.violet, Nova.blue]
        card(CGRect(x: X(0.08), y: Y(0.16), width: w * 0.26, height: h * 0.36), colors: backCols, angle: -9, face: false)
        card(CGRect(x: X(0.37), y: Y(0.10), width: w * 0.26, height: h * 0.36), colors: [Nova.pink, Nova.violet], angle: 2, face: false)
        card(CGRect(x: X(0.66), y: Y(0.16), width: w * 0.26, height: h * 0.36), colors: backCols, angle: 9, face: false)
        // Revealed cards.
        let cream = [Color(red: 0.99, green: 0.96, blue: 0.9), Color(red: 0.92, green: 0.86, blue: 0.78)]
        let c1 = CGRect(x: X(0.20), y: Y(0.52), width: w * 0.27, height: h * 0.38)
        card(c1, colors: cream, angle: -5)
        star(c1Centre(c1), r: u * 0.085, color: Nova.amber)
        let c2 = CGRect(x: X(0.53), y: Y(0.52), width: w * 0.27, height: h * 0.38)
        card(c2, colors: cream, angle: 5)
        heart(c1Centre(c2), s: u * 0.085, color: Nova.pink)
    }

    func c1Centre(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    mutating func star(_ c: CGPoint, r: CGFloat, color: Color) {
        var p = Path()
        for i in 0..<10 {
            let ang = -Double.pi / 2 + Double(i) * Double.pi / 5
            let rad = i % 2 == 0 ? r : r * 0.45
            let pt = CGPoint(x: c.x + CGFloat(cos(ang)) * rad, y: c.y + CGFloat(sin(ang)) * rad)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        gc.fill(p, with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.3), color]),
                                         startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: c.y + r)))
    }

    mutating func heart(_ c: CGPoint, s: CGFloat, color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y + s * 0.95))
        p.addCurve(to: CGPoint(x: c.x - s * 1.05, y: c.y - s * 0.05),
                   control1: CGPoint(x: c.x - s * 0.6, y: c.y + s * 0.5), control2: CGPoint(x: c.x - s * 1.05, y: c.y - s * 0.5))
        p.addCurve(to: CGPoint(x: c.x, y: c.y - s * 0.38),
                   control1: CGPoint(x: c.x - s * 0.5, y: c.y - s * 1.0), control2: CGPoint(x: c.x - s * 0.18, y: c.y - s * 0.8))
        p.addCurve(to: CGPoint(x: c.x + s * 1.05, y: c.y - s * 0.05),
                   control1: CGPoint(x: c.x + s * 0.18, y: c.y - s * 0.8), control2: CGPoint(x: c.x + s * 0.5, y: c.y - s * 1.0))
        p.addCurve(to: CGPoint(x: c.x, y: c.y + s * 0.95),
                   control1: CGPoint(x: c.x + s * 1.05, y: c.y - s * 0.5), control2: CGPoint(x: c.x + s * 0.6, y: c.y + s * 0.5))
        p.closeSubpath()
        gc.fill(p, with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.25), color]),
                                         startPoint: CGPoint(x: c.x, y: c.y - s), endPoint: CGPoint(x: c.x, y: c.y + s)))
    }

    /// Puissance 4: translucent blue rack, empty holes, dropped glossy tokens.
    mutating func connect4() {
        let board = CGRect(x: X(0.22), y: Y(0.12), width: w * 0.56, height: h * 0.78)
        tile(board, rad: u * 0.05, colors: [Nova.blue.opacity(0.92), Color(red: 0.1, green: 0.25, blue: 0.75)])
        let cols = 4, rows = 3
        let cw = board.width / CGFloat(cols), chh = board.height / CGFloat(rows)
        let hr = min(cw, chh) * 0.36
        func holeCenter(_ c: Int, _ r: Int) -> CGPoint {
            CGPoint(x: board.minX + cw * (CGFloat(c) + 0.5), y: board.minY + chh * (CGFloat(r) + 0.5))
        }
        for c in 0..<cols {
            for r in 0..<rows {
                let hc = holeCenter(c, r)
                gc.fill(Path(ellipseIn: CGRect(x: hc.x - hr, y: hc.y - hr, width: hr * 2, height: hr * 2)),
                        with: .color(Color(red: 0.02, green: 0.05, blue: 0.16)))
                gc.stroke(Path(ellipseIn: CGRect(x: hc.x - hr, y: hc.y - hr, width: hr * 2, height: hr * 2)),
                          with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: max(1, u * 0.01)))
            }
        }
        // Tokens already in the rack (bottom row + one above).
        token(holeCenter(1, 2), r: hr * 0.96, colors: [Color(red: 1, green: 0.85, blue: 0.25), Nova.amber])
        token(holeCenter(2, 2), r: hr * 0.96, colors: [Color(red: 1, green: 0.45, blue: 0.62), Nova.pink])
        token(holeCenter(2, 1), r: hr * 0.96, colors: [Color(red: 1, green: 0.85, blue: 0.25), Nova.amber])
        // Token falling into column 0, with motion streaks.
        let fall = CGPoint(x: holeCenter(0, 0).x, y: board.minY - hr * 0.55)
        var streaks = Path()
        for dx in [-0.5, 0.0, 0.5] {
            streaks.move(to: CGPoint(x: fall.x + hr * dx, y: fall.y - hr * 1.15))
            streaks.addLine(to: CGPoint(x: fall.x + hr * dx, y: fall.y - hr * 0.75))
        }
        stroke(streaks, color: .white.opacity(0.55), width: max(1.5, u * 0.012))
        token(fall, r: hr * 0.96, colors: [Color(red: 1, green: 0.45, blue: 0.62), Nova.pink])
    }

    /// Ludo: colourful home board with pawns and a big die in front.
    mutating func ludo() {
        let board = CGRect(x: X(0.10), y: Y(0.10), width: w * 0.66, height: h * 0.80)
        tile(board, rad: u * 0.045, colors: [Color(red: 0.99, green: 0.95, blue: 0.86), Color(red: 0.94, green: 0.88, blue: 0.76)])
        let homes: [(CGFloat, CGFloat, Color)] = [
            (0.16, 0.18, Nova.pink), (0.58, 0.18, Nova.blue), (0.16, 0.62, Color(red: 0.2, green: 0.95, blue: 0.6)), (0.58, 0.62, Nova.amber),
        ]
        for (fx, fy, col) in homes {
            let hr = CGRect(x: X(fx), y: Y(fy), width: w * 0.16, height: h * 0.20)
            tile(hr, rad: u * 0.03, colors: [col.mix(with: .white, by: 0.25), col], depth: u * 0.02)
            for (dx, dy) in [(0.3, 0.3), (0.7, 0.3), (0.3, 0.7), (0.7, 0.7)] {
                let c = CGPoint(x: hr.minX + hr.width * dx, y: hr.minY + hr.height * dy)
                gc.fill(Path(ellipseIn: CGRect(x: c.x - u * 0.016, y: c.y - u * 0.016, width: u * 0.032, height: u * 0.032)), with: .color(.white.opacity(0.85)))
            }
        }
        // Centre star.
        star(P(0.43, 0.50), r: u * 0.055, color: Nova.violet)
        // Two pawns on the track.
        pawn(at: P(0.43, 0.30), s: u * 0.16, color: Nova.pink)
        pawn(at: P(0.43, 0.72), s: u * 0.16, color: Nova.blue)
        // Big die in front, bottom right.
        die(center: P(0.83, 0.74), side: u * 0.30, value: 5,
            face: [Color(red: 1, green: 0.98, blue: 0.95), Color(red: 0.95, green: 0.9, blue: 0.86)], pip: Nova.pink, angle: 12)
    }

    mutating func pawn(at c: CGPoint, s: CGFloat, color: Color) {
        shadow(CGPoint(x: c.x, y: c.y + s * 0.42), rx: s * 0.34, ry: s * 0.11, opacity: 0.4)
        // Body: flared trapezoid.
        var body = Path()
        body.move(to: CGPoint(x: c.x - s * 0.16, y: c.y - s * 0.05))
        body.addCurve(to: CGPoint(x: c.x - s * 0.34, y: c.y + s * 0.38),
                      control1: CGPoint(x: c.x - s * 0.26, y: c.y + s * 0.18), control2: CGPoint(x: c.x - s * 0.32, y: c.y + s * 0.3))
        body.addLine(to: CGPoint(x: c.x + s * 0.34, y: c.y + s * 0.38))
        body.addCurve(to: CGPoint(x: c.x + s * 0.16, y: c.y - s * 0.05),
                      control1: CGPoint(x: c.x + s * 0.32, y: c.y + s * 0.3), control2: CGPoint(x: c.x + s * 0.26, y: c.y + s * 0.18))
        body.closeSubpath()
        gc.fill(body, with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.35), color, color.mix(with: .black, by: 0.3)]),
                                            startPoint: CGPoint(x: c.x - s * 0.3, y: c.y), endPoint: CGPoint(x: c.x + s * 0.3, y: c.y)))
        gc.fill(Path(ellipseIn: CGRect(x: c.x - s * 0.19, y: c.y - s * 0.42, width: s * 0.38, height: s * 0.38)),
                with: .radialGradient(Gradient(colors: [color.mix(with: .white, by: 0.5), color]),
                                      center: CGPoint(x: c.x - s * 0.07, y: c.y - s * 0.16), startRadius: 0, endRadius: s * 0.3))
    }

    /// Serpents & Échelles: winding numbered path, a ladder and a friendly snake.
    mutating func snakesLadders() {
        // Winding path: bottom row L→R, top row R→L, five squares each.
        let sqW = w * 0.155, sqH = h * 0.24, gap = w * 0.012
        let cols: [Color] = [Nova.mint, Nova.blue, Nova.amber, Nova.pink, Nova.cyan]
        for row in 0..<2 {
            let fy: CGFloat = row == 0 ? 0.60 : 0.14
            for i in 0..<5 {
                let col = row == 0 ? i : 4 - i
                let r = CGRect(x: X(0.06) + CGFloat(col) * (sqW + gap), y: Y(fy), width: sqW, height: sqH)
                let c = cols[(row * 5 + i) % 5]
                tile(r, rad: u * 0.03, colors: [c.mix(with: .white, by: 0.22), c], depth: u * 0.025)
                text("\(row * 5 + i + 1)", at: CGPoint(x: r.midX, y: r.midY), size: u * 0.062, color: .white)
            }
        }
        // Connector between the rows (right side U-turn).
        var join = Path()
        join.move(to: P(0.87, 0.60))
        join.addCurve(to: P(0.87, 0.38), control1: P(0.97, 0.55), control2: P(0.97, 0.43))
        join.addLine(to: P(0.87, 0.38))
        stroke(join, color: .white.opacity(0.35), width: u * 0.018)

        // Ladder from the start up to the top row.
        let wood = Color(red: 0.62, green: 0.4, blue: 0.2)
        let a = P(0.20, 0.82), b = P(0.42, 0.30)
        let off = CGPoint(x: -(b.y - a.y), y: b.x - a.x)
        let len = max(1, hypot(off.x, off.y))
        let n = CGPoint(x: off.x / len * u * 0.032, y: off.y / len * u * 0.032)
        func lp(_ t: Double, _ side: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * CGFloat(t) + n.x * side, y: a.y + (b.y - a.y) * CGFloat(t) + n.y * side)
        }
        for side in [-1.0, 1.0] {
            var rail = Path(); rail.move(to: lp(0, side)); rail.addLine(to: lp(1, side))
            stroke(rail, color: wood, width: u * 0.022)
        }
        for t in [0.12, 0.32, 0.52, 0.72, 0.92] {
            var rung = Path(); rung.move(to: lp(t, -1)); rung.addLine(to: lp(t, 1))
            stroke(rung, color: wood.mix(with: .white, by: 0.15), width: u * 0.016)
        }

        // Snake coiling on the right.
        let spts = Array(zip([0.66, 0.76, 0.84, 0.80, 0.88], [0.80, 0.68, 0.72, 0.56, 0.50])).map { P($0.0, $0.1) }
        for (i, p) in spts.enumerated() {
            let r = u * 0.048 * (1 - Double(i) * 0.05)
            let col = Color(red: 0.2, green: 0.85, blue: 0.45).mix(with: Nova.mint, by: Double(i) / 4)
            gc.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r * 0.8, width: r * 2, height: r * 1.6)),
                    with: .radialGradient(Gradient(colors: [col.mix(with: .white, by: 0.4), col]),
                                          center: CGPoint(x: p.x - r * 0.3, y: p.y - r * 0.3), startRadius: 0, endRadius: r * 1.4))
        }
        let hd = spts.last!
        gc.fill(Path(ellipseIn: CGRect(x: hd.x - u * 0.045, y: hd.y - u * 0.04, width: u * 0.09, height: u * 0.08)),
                with: .radialGradient(Gradient(colors: [Nova.mint.mix(with: .white, by: 0.3), Color(red: 0.15, green: 0.75, blue: 0.4)]),
                                      center: CGPoint(x: hd.x - u * 0.015, y: hd.y - u * 0.015), startRadius: 0, endRadius: u * 0.07))
        var tg = Path()
        tg.move(to: CGPoint(x: hd.x + u * 0.04, y: hd.y + u * 0.02))
        tg.addLine(to: CGPoint(x: hd.x + u * 0.09, y: hd.y + u * 0.035))
        stroke(tg, color: Nova.pink, width: max(1.5, u * 0.01))
        pawn(at: P(0.16, 0.78), s: u * 0.14, color: Nova.pink)
        cloud(P(0.52, 0.12), r: u * 0.05)
    }

    mutating func cloud(_ c: CGPoint, r: CGFloat) {
        for (dx, dy, s) in [(-1.0, 0.25, 0.7), (0.0, 0.0, 1.0), (1.0, 0.3, 0.65)] {
            gc.fill(Path(ellipseIn: CGRect(x: c.x + r * dx - r * s, y: c.y + r * dy - r * s * 0.62, width: r * s * 2, height: r * s * 1.24)),
                    with: .color(.white.opacity(0.22)))
        }
    }

    /// Dames: perspective wooden board with glossy tokens and a crowned dame.
    mutating func checkers() {
        func corner(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint { P(fx, fy) }
        let tl = corner(0.24, 0.16), tr = corner(0.76, 0.16), br = corner(0.90, 0.84), bl = corner(0.10, 0.84)
        func boardPoint(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
            let topX = tl.x + (tr.x - tl.x) * fx, botX = bl.x + (br.x - bl.x) * fx
            let topY = tl.y, botY = bl.y
            return CGPoint(x: topX + (botX - topX) * fy, y: topY + (botY - topY) * fy)
        }
        let light = Color(red: 0.85, green: 0.62, blue: 0.36)
        let dark = Color(red: 0.36, green: 0.22, blue: 0.12)
        for row in 0..<4 {
            for col in 0..<8 {
                let f0 = CGFloat(col) / 8, f1 = CGFloat(col + 1) / 8
                let r0 = CGFloat(row) / 4, r1 = CGFloat(row + 1) / 4
                var quad = Path()
                quad.move(to: boardPoint(f0, r0)); quad.addLine(to: boardPoint(f1, r0))
                quad.addLine(to: boardPoint(f1, r1)); quad.addLine(to: boardPoint(f0, r1))
                quad.closeSubpath()
                gc.fill(quad, with: .color((row + col) % 2 == 0 ? light : dark))
            }
        }
        var frame = Path()
        frame.move(to: tl); frame.addLine(to: tr); frame.addLine(to: br); frame.addLine(to: bl); frame.closeSubpath()
        gc.fill(frame, with: .linearGradient(Gradient(colors: [.white.opacity(0.14), .clear, .black.opacity(0.28)]),
                                             startPoint: CGPoint(x: 0, y: tl.y), endPoint: CGPoint(x: 0, y: bl.y)))
        gc.stroke(frame, with: .color(Color(red: 0.5, green: 0.32, blue: 0.16)), style: StrokeStyle(lineWidth: max(2, u * 0.018)))

        // Perspective token: stacked ellipses (edge, face, highlight).
        func perspToken(_ fx: CGFloat, _ fy: CGFloat, r: CGFloat, color: Color, crowned: Bool = false) {
            let c = boardPoint(fx, fy)
            let ry = r * 0.42
            shadow(CGPoint(x: c.x, y: c.y + ry * 0.8), rx: r * 1.05, ry: ry * 0.7, opacity: 0.4)
            gc.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - ry + r * 0.22, width: r * 2, height: ry * 2)),
                    with: .color(color.mix(with: .black, by: 0.45)))
            gc.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - ry, width: r * 2, height: ry * 2)),
                    with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.35), color]),
                                          startPoint: CGPoint(x: c.x - r, y: c.y), endPoint: CGPoint(x: c.x + r, y: c.y)))
            gc.stroke(Path(ellipseIn: CGRect(x: c.x - r * 0.66, y: c.y - ry * 0.62, width: r * 1.32, height: ry * 1.24)),
                      with: .color(.black.opacity(0.2)), style: StrokeStyle(lineWidth: max(1, r * 0.08)))
            gc.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.5, y: c.y - ry * 0.72, width: r * 0.5, height: ry * 0.5)),
                    with: .color(.white.opacity(0.55)))
            if crowned {
                var p = Path()
                let pts: [(CGFloat, CGFloat)] = [(-0.5, -0.2), (-0.5, 0.3), (0.5, 0.3), (0.5, -0.2), (0.24, 0.02), (0, -0.42), (-0.24, 0.02)]
                p.move(to: CGPoint(x: c.x + pts[0].0 * r, y: c.y + pts[0].1 * r * 0.45))
                for pt in pts.dropFirst() { p.addLine(to: CGPoint(x: c.x + pt.0 * r, y: c.y + pt.1 * r * 0.45)) }
                p.closeSubpath()
                gc.fill(p, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.45), Nova.amber]),
                                                 startPoint: CGPoint(x: c.x, y: c.y - r * 0.5), endPoint: CGPoint(x: c.x, y: c.y + r * 0.3)))
            }
        }
        let darkTok = Color(red: 0.16, green: 0.12, blue: 0.22)
        let lightTok = Color(red: 0.97, green: 0.92, blue: 0.82)
        perspToken(0.20, 0.30, r: u * 0.052, color: darkTok)
        perspToken(0.38, 0.24, r: u * 0.052, color: darkTok)
        perspToken(0.62, 0.30, r: u * 0.052, color: darkTok)
        perspToken(0.34, 0.68, r: u * 0.064, color: lightTok)
        perspToken(0.66, 0.62, r: u * 0.064, color: lightTok)
        perspToken(0.50, 0.82, r: u * 0.082, color: lightTok, crowned: true)
    }

    /// 2048: warm ceramic grid climbing to a big gold 2048 tile.
    mutating func g2048() {
        let ramp: [Color] = [
            Color(red: 0.93, green: 0.87, blue: 0.76), Color(red: 0.95, green: 0.8, blue: 0.6),
            Color(red: 0.97, green: 0.68, blue: 0.42), Color(red: 0.98, green: 0.58, blue: 0.3),
            Color(red: 0.95, green: 0.45, blue: 0.25), Color(red: 0.9, green: 0.35, blue: 0.28),
            Color(red: 0.6, green: 0.35, blue: 0.55), Color(red: 0.35, green: 0.28, blue: 0.5),
        ]
        let values = ["2", "4", "8", "16", "32", "64", "128", "256", ""]
        let gx = X(0.10), gy = Y(0.14), gw = w * 0.58, gh = h * 0.72
        let gap = u * 0.025
        let tw = (gw - gap * 2) / 3, th = (gh - gap * 2) / 3
        for i in 0..<9 {
            let col = i % 3, row = i / 3
            let r = CGRect(x: gx + CGFloat(col) * (tw + gap), y: gy + CGFloat(row) * (th + gap), width: tw, height: th)
            if values[i].isEmpty {
                tile(r, rad: u * 0.03, colors: [Color.white.opacity(0.10), Color.white.opacity(0.04)])
            } else {
                let c = ramp[i]
                tile(r, rad: u * 0.03, colors: [c.mix(with: .white, by: 0.18), c])
                let darkText = i < 4
                text(values[i], at: CGPoint(x: r.midX, y: r.midY), size: u * 0.105,
                     color: darkText ? Color(red: 0.35, green: 0.24, blue: 0.14) : .white)
            }
        }
        // Big gold 2048 tile, tilted, overlapping the grid corner.
        let big = CGRect(x: X(0.62), y: Y(0.48), width: u * 0.42, height: u * 0.42)
        let old = gc.transform
        gc.translateBy(x: big.midX, y: big.midY)
        gc.rotate(by: .degrees(7))
        gc.translateBy(x: -big.midX, y: -big.midY)
        shadow(CGPoint(x: big.midX, y: big.maxY + u * 0.03), rx: big.width * 0.48, ry: u * 0.04, opacity: 0.4)
        tile(big, rad: u * 0.05, colors: [Color(red: 1, green: 0.82, blue: 0.35), Color(red: 0.98, green: 0.62, blue: 0.18)])
        text("2048", at: CGPoint(x: big.midX, y: big.midY), size: u * 0.135, color: Color(red: 0.4, green: 0.25, blue: 0.05))
        gc.transform = old
        sparkle(P(0.86, 0.18), r: u * 0.032, color: Nova.amber, opacity: 0.9)
        sparkle(P(0.74, 0.38), r: u * 0.022, color: .white, opacity: 0.8)
    }

    /// Pierre-Feuille-Ciseaux: burst behind stone, sheet and scissors.
    mutating func rps() {
        star(P(0.5, 0.46), r: u * 0.40, color: Nova.amber.opacity(0.16).mix(with: .clear, by: 0))
        // Rock: glossy grey stone with cracks.
        let rock = P(0.18, 0.46)
        token(rock, r: u * 0.115, colors: [Color(red: 0.72, green: 0.72, blue: 0.78), Color(red: 0.42, green: 0.42, blue: 0.5)])
        var cracks = Path()
        cracks.move(to: CGPoint(x: rock.x - u * 0.04, y: rock.y - u * 0.05))
        cracks.addLine(to: CGPoint(x: rock.x - u * 0.01, y: rock.y + u * 0.01))
        cracks.addLine(to: CGPoint(x: rock.x - u * 0.05, y: rock.y + u * 0.05))
        cracks.move(to: CGPoint(x: rock.x + u * 0.03, y: rock.y - u * 0.06))
        cracks.addLine(to: CGPoint(x: rock.x + u * 0.015, y: rock.y))
        stroke(cracks, color: .black.opacity(0.3), width: max(1, u * 0.01))
        // Paper: white sheet with ruled lines.
        let paper = CGRect(x: X(0.39), y: Y(0.26), width: w * 0.24, height: h * 0.42)
        card(paper, colors: [Color.white, Color(red: 0.92, green: 0.92, blue: 0.9)], angle: -6)
        let old = gc.transform
        gc.translateBy(x: paper.midX, y: paper.midY)
        gc.rotate(by: .degrees(-6))
        gc.translateBy(x: -paper.midX, y: -paper.midY)
        var lines = Path()
        for i in 0..<4 {
            let ly = paper.minY + paper.height * (0.28 + CGFloat(i) * 0.16)
            lines.move(to: CGPoint(x: paper.minX + paper.width * 0.18, y: ly))
            lines.addLine(to: CGPoint(x: paper.maxX - paper.width * 0.18, y: ly))
        }
        stroke(lines, color: Nova.blue.opacity(0.5), width: max(1.2, u * 0.01))
        gc.transform = old
        // Scissors: two blades and two pink handle rings.
        let sc = P(0.82, 0.46)
        let silver = Color(red: 0.82, green: 0.85, blue: 0.9)
        var blades = Path()
        blades.move(to: CGPoint(x: sc.x - u * 0.10, y: sc.y - u * 0.13))
        blades.addLine(to: CGPoint(x: sc.x + u * 0.02, y: sc.y + u * 0.02))
        blades.addLine(to: CGPoint(x: sc.x + u * 0.06, y: sc.y - u * 0.11))
        blades.move(to: CGPoint(x: sc.x - u * 0.10, y: sc.y + u * 0.13))
        blades.addLine(to: CGPoint(x: sc.x + u * 0.02, y: sc.y + u * 0.02))
        blades.addLine(to: CGPoint(x: sc.x + u * 0.09, y: sc.y + u * 0.10))
        stroke(blades, color: silver, width: u * 0.026)
        for dy in [-0.13, 0.13] {
            gc.stroke(Path(ellipseIn: CGRect(x: sc.x - u * 0.145, y: sc.y + u * dy - u * 0.045, width: u * 0.09, height: u * 0.09)),
                      with: .color(Nova.pink), style: StrokeStyle(lineWidth: u * 0.02))
        }
        gc.fill(Path(ellipseIn: CGRect(x: sc.x - u * 0.018, y: sc.y - u * 0.018, width: u * 0.036, height: u * 0.036)), with: .color(Nova.amber))
        text("VS", at: P(0.50, 0.82), size: u * 0.09, color: .white.opacity(0.85))
        sparkle(P(0.12, 0.14), r: u * 0.028, color: .white, opacity: 0.7)
        sparkle(P(0.90, 0.78), r: u * 0.026, color: Nova.pink, opacity: 0.8)
    }

    /// Pendu: chalk gallows, stick figure and the word to find.
    mutating func hangman() {
        let chalk = Color.white.opacity(0.88)
        let woodC = Color(red: 0.75, green: 0.62, blue: 0.45)
        let bx = X(0.16)
        var gallows = Path()
        gallows.move(to: CGPoint(x: bx, y: Y(0.84))); gallows.addLine(to: CGPoint(x: bx, y: Y(0.16)))
        gallows.addLine(to: CGPoint(x: X(0.52), y: Y(0.16)))
        gallows.move(to: CGPoint(x: bx, y: Y(0.84))); gallows.addLine(to: CGPoint(x: X(0.32), y: Y(0.84)))
        gallows.move(to: CGPoint(x: bx, y: Y(0.34))); gallows.addLine(to: CGPoint(x: X(0.27), y: Y(0.20)))
        stroke(gallows, color: woodC, width: u * 0.024)
        var rope = Path()
        rope.move(to: P(0.52, 0.16)); rope.addLine(to: P(0.52, 0.30))
        stroke(rope, color: Nova.amber, width: u * 0.014)
        // Figure (head, body, arms, legs) — chalk-white.
        let hd = P(0.52, 0.39), hr = u * 0.075
        gc.stroke(Path(ellipseIn: CGRect(x: hd.x - hr, y: hd.y - hr, width: hr * 2, height: hr * 2)),
                  with: .color(chalk), style: StrokeStyle(lineWidth: u * 0.02))
        var fig = Path()
        fig.move(to: P(0.52, 0.465)); fig.addLine(to: P(0.52, 0.66))
        fig.move(to: P(0.52, 0.52)); fig.addLine(to: P(0.41, 0.60))
        fig.move(to: P(0.52, 0.52)); fig.addLine(to: P(0.63, 0.60))
        fig.move(to: P(0.52, 0.66)); fig.addLine(to: P(0.43, 0.79))
        fig.move(to: P(0.52, 0.66)); fig.addLine(to: P(0.61, 0.79))
        stroke(fig, color: chalk, width: u * 0.02)
        // Face: two eyes + worried mouth.
        for dx in [-0.3, 0.3] {
            gc.fill(Path(ellipseIn: CGRect(x: hd.x + hr * dx - 2, y: hd.y - hr * 0.25 - 2, width: 4.5, height: 4.5)), with: .color(chalk))
        }
        var mouth = Path()
        mouth.move(to: CGPoint(x: hd.x - hr * 0.3, y: hd.y + hr * 0.5))
        mouth.addCurve(to: CGPoint(x: hd.x + hr * 0.3, y: hd.y + hr * 0.5),
                       control1: CGPoint(x: hd.x - hr * 0.1, y: hd.y + hr * 0.28), control2: CGPoint(x: hd.x + hr * 0.1, y: hd.y + hr * 0.28))
        stroke(mouth, color: chalk, width: max(1.5, u * 0.012))
        // Word to find: N O _ A on the slate.
        let word = ["N", "O", "·", "A"]
        for i in 0..<4 {
            let cx = X(0.66) + CGFloat(i) * w * 0.085
            if word[i] != "·" { text(word[i], at: CGPoint(x: cx, y: Y(0.82)), size: u * 0.085, color: chalk) }
            var under = Path()
            under.move(to: CGPoint(x: cx - u * 0.035, y: Y(0.895)))
            under.addLine(to: CGPoint(x: cx + u * 0.035, y: Y(0.895)))
            stroke(under, color: i == 2 ? Nova.pink : chalk.opacity(0.7), width: u * 0.014)
        }
        sparkle(P(0.84, 0.20), r: u * 0.028, color: .white, opacity: 0.55)
        sparkle(P(0.12, 0.12), r: u * 0.022, color: .white, opacity: 0.5)
    }

    /// Petit Bac: ruled notebook sheet, giant letter, pencil.
    mutating func petitBac() {
        let sheet = CGRect(x: X(0.18), y: Y(0.08), width: w * 0.52, height: h * 0.84)
        let old = gc.transform
        gc.translateBy(x: sheet.midX, y: sheet.midY)
        gc.rotate(by: .degrees(-4))
        gc.translateBy(x: -sheet.midX, y: -sheet.midY)
        tile(sheet, rad: u * 0.03, colors: [Color(red: 0.99, green: 0.98, blue: 0.94), Color(red: 0.93, green: 0.92, blue: 0.86)])
        var rules = Path()
        var ly = sheet.minY + sheet.height * 0.16
        while ly < sheet.maxY - 8 {
            rules.move(to: CGPoint(x: sheet.minX + 8, y: ly))
            rules.addLine(to: CGPoint(x: sheet.maxX - 8, y: ly))
            ly += sheet.height * 0.11
        }
        stroke(rules, color: Nova.blue.opacity(0.22), width: 1)
        var margin = Path()
        margin.move(to: CGPoint(x: sheet.minX + sheet.width * 0.16, y: sheet.minY + 6))
        margin.addLine(to: CGPoint(x: sheet.minX + sheet.width * 0.16, y: sheet.maxY - 6))
        stroke(margin, color: Nova.pink.opacity(0.55), width: max(1.2, u * 0.01))
        gc.transform = old
        text("B", at: P(0.44, 0.36), size: u * 0.34, color: Color(red: 0.02, green: 0.55, blue: 0.42))
        // Category rows with check dots.
        for (i, fy) in [0.62, 0.74, 0.86].enumerated() {
            let c = P(0.34, fy)
            gc.fill(Path(ellipseIn: CGRect(x: c.x - u * 0.02, y: c.y - u * 0.02, width: u * 0.04, height: u * 0.04)),
                    with: .color(i == 0 ? Nova.mint : Color.white.opacity(0.9)))
            if i == 0 {
                var check = Path()
                check.move(to: CGPoint(x: c.x - u * 0.012, y: c.y + u * 0.002))
                check.addLine(to: CGPoint(x: c.x - u * 0.003, y: c.y + u * 0.012))
                check.addLine(to: CGPoint(x: c.x + u * 0.014, y: c.y - u * 0.012))
                stroke(check, color: Color(red: 0.02, green: 0.3, blue: 0.22), width: max(1.5, u * 0.012))
            }
        }
        // Pencil leaning on the sheet.
        let pc = P(0.80, 0.72)
        let po = gc.transform
        gc.translateBy(x: pc.x, y: pc.y)
        gc.rotate(by: .degrees(38))
        gc.translateBy(x: -pc.x, y: -pc.y)
        let pw = u * 0.055, pl = u * 0.42
        tile(CGRect(x: pc.x - pw / 2, y: pc.y - pl / 2, width: pw, height: pl * 0.72), rad: pw * 0.18,
             colors: [Nova.amber, Color(red: 0.95, green: 0.65, blue: 0.1)], depth: u * 0.015)
        var tip = Path()
        tip.move(to: CGPoint(x: pc.x - pw / 2, y: pc.y + pl * 0.22))
        tip.addLine(to: CGPoint(x: pc.x + pw / 2, y: pc.y + pl * 0.22))
        tip.addLine(to: CGPoint(x: pc.x, y: pc.y + pl * 0.42))
        tip.closeSubpath()
        gc.fill(tip, with: .color(Color(red: 0.92, green: 0.8, blue: 0.62)))
        var lead = Path()
        lead.move(to: CGPoint(x: pc.x - pw * 0.14, y: pc.y + pl * 0.36))
        lead.addLine(to: CGPoint(x: pc.x + pw * 0.14, y: pc.y + pl * 0.36))
        lead.addLine(to: CGPoint(x: pc.x, y: pc.y + pl * 0.42))
        lead.closeSubpath()
        gc.fill(lead, with: .color(Color(red: 0.15, green: 0.15, blue: 0.18)))
        gc.fill(Path(roundedRect: CGRect(x: pc.x - pw / 2, y: pc.y - pl / 2 - u * 0.035, width: pw, height: u * 0.04), cornerRadius: pw * 0.18),
                with: .color(Nova.pink))
        gc.transform = po
        sparkle(P(0.12, 0.18), r: u * 0.028, color: Nova.mint, opacity: 0.85)
    }

    /// One domino tile (two halves of pips), optionally tilted.
    mutating func domino(at c: CGPoint, wdt: CGFloat, hgt: CGFloat, a: Int, b: Int, angle: Double) {
        let old = gc.transform
        gc.translateBy(x: c.x, y: c.y)
        gc.rotate(by: .degrees(angle))
        gc.translateBy(x: -c.x, y: -c.y)
        shadow(CGPoint(x: c.x, y: c.y + hgt * 0.52), rx: wdt * 0.55, ry: u * 0.03, opacity: 0.4)
        let r = CGRect(x: c.x - wdt / 2, y: c.y - hgt / 2, width: wdt, height: hgt)
        tile(r, rad: u * 0.028, colors: [Color(red: 0.99, green: 0.97, blue: 0.92), Color(red: 0.9, green: 0.86, blue: 0.78)])
        var mid = Path()
        mid.move(to: CGPoint(x: r.minX + 4, y: r.midY)); mid.addLine(to: CGPoint(x: r.maxX - 4, y: r.midY))
        stroke(mid, color: .black.opacity(0.35), width: max(1.2, u * 0.01))
        let topHalf = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2)
        let botHalf = CGRect(x: r.minX, y: r.midY, width: r.width, height: r.height / 2)
        pips(in: topHalf, value: a, color: Color(red: 0.12, green: 0.12, blue: 0.16), radius: min(wdt, hgt) * 0.085)
        pips(in: botHalf, value: b, color: Nova.pink, radius: min(wdt, hgt) * 0.085)
        gc.transform = old
    }

    /// Dominos: a toppling cascade across the felt, spinner in front.
    mutating func dominoes() {
        let falls: [(CGFloat, CGFloat, Double, Int, Int)] = [
            (0.14, 0.66, -16, 6, 3), (0.30, 0.54, -6, 3, 5), (0.47, 0.44, 4, 5, 2),
            (0.64, 0.36, 14, 2, 6), (0.81, 0.30, 26, 6, 4),
        ]
        for (fx, fy, ang, a, b) in falls {
            domino(at: P(fx, fy), wdt: u * 0.17, hgt: u * 0.36, a: a, b: b, angle: ang)
        }
        // Last domino already fallen flat.
        domino(at: P(0.88, 0.62), wdt: u * 0.36, hgt: u * 0.17, a: 4, b: 4, angle: 78)
        // Spinner (double) lying across the front.
        domino(at: P(0.38, 0.84), wdt: u * 0.38, hgt: u * 0.18, a: 6, b: 6, angle: -4)
        sparkle(P(0.10, 0.18), r: u * 0.028, color: Nova.amber, opacity: 0.85)
        sparkle(P(0.92, 0.14), r: u * 0.024, color: .white, opacity: 0.8)
    }

    /// Fan of cards around a low pivot (crazyEights & novaColor share the rig).
    /// Rotates the context around the fan pivot; returns the transform to restore afterwards.
    mutating func beginFan(_ ang: Double) -> CGAffineTransform {
        let pivot = P(0.5, 1.12)
        let old = gc.transform
        gc.translateBy(x: pivot.x, y: pivot.y)
        gc.rotate(by: .degrees(ang))
        gc.translateBy(x: -pivot.x, y: -pivot.y)
        return old
    }

    mutating func crazyEights() {
        let cw = w * 0.27, chh = h * 0.52
        let base = CGRect(x: X(0.5) - cw / 2, y: Y(0.16), width: cw, height: chh)
        for ang in [-34.0, -17, 0, 17, 34] {
            let fanOld = beginFan(ang)
            defer { gc.transform = fanOld }
            if ang == 0 {
                card(base, colors: [Color.white, Color(red: 0.93, green: 0.93, blue: 0.94)])
                text("8", at: CGPoint(x: base.midX, y: base.midY + u * 0.01), size: u * 0.24, color: Color(red: 0.08, green: 0.1, blue: 0.16))
                club(at: CGPoint(x: base.minX + base.width * 0.16, y: base.minY + base.height * 0.13), r: u * 0.028, color: Color(red: 0.08, green: 0.1, blue: 0.16))
                club(at: CGPoint(x: base.maxX - base.width * 0.16, y: base.maxY - base.height * 0.13), r: u * 0.028, color: Color(red: 0.08, green: 0.1, blue: 0.16))
            } else {
                card(base, colors: [Nova.cyan, Nova.blue], angle: 0, face: false)
            }
        }
        // Wild colour card leaning in front, right.
        let wild = CGRect(x: X(0.72), y: Y(0.52), width: w * 0.20, height: h * 0.34)
        card(wild, colors: [Color.white, Color(red: 0.94, green: 0.94, blue: 0.95)], angle: 14)
        let old = gc.transform
        gc.translateBy(x: wild.midX, y: wild.midY)
        gc.rotate(by: .degrees(14))
        gc.translateBy(x: -wild.midX, y: -wild.midY)
        let qw = wild.width * 0.36, qh = wild.height * 0.3
        let quads: [(CGFloat, CGFloat, Color)] = [
            (0.14, 0.16, Nova.pink), (0.52, 0.16, Nova.amber), (0.14, 0.52, Nova.cyan), (0.52, 0.52, Color(red: 0.2, green: 0.95, blue: 0.6)),
        ]
        for (fx, fy, col) in quads {
            let qr = CGRect(x: wild.minX + wild.width * fx, y: wild.minY + wild.height * fy, width: qw, height: qh)
            tile(qr, rad: u * 0.018, colors: [col.mix(with: .white, by: 0.2), col], depth: u * 0.012)
        }
        gc.transform = old
    }

    mutating func club(at c: CGPoint, r: CGFloat, color: Color) {
        for (dx, dy) in [(0.0, -0.55), (-0.5, 0.25), (0.5, 0.25)] {
            gc.fill(Path(ellipseIn: CGRect(x: c.x + r * dx - r * 0.62, y: c.y + r * dy - r * 0.62, width: r * 1.24, height: r * 1.24)),
                    with: .color(color.opacity(0.92)))
        }
        var stem = Path()
        stem.move(to: c)
        stem.addLine(to: CGPoint(x: c.x + r * 0.3, y: c.y + r * 1.15))
        stroke(stem, color: color, width: r * 0.55)
    }

    /// Nova Color: neon fan, a glowing "+2" card and a wild card.
    mutating func novaColor() {
        let cw = w * 0.27, chh = h * 0.52
        let base = CGRect(x: X(0.5) - cw / 2, y: Y(0.16), width: cw, height: chh)
        let backs: [Double: [Color]] = [-30: [Nova.pink, Nova.violet], -15: [Nova.amber, Nova.pink], 15: [Nova.cyan, Nova.blue], 30: [Nova.mint, Nova.cyan]]
        for ang in [-30.0, -15, 0, 15, 30] {
            let fanOld = beginFan(ang)
            defer { gc.transform = fanOld }
            if ang == 0 {
                card(base, colors: [Color(red: 0.07, green: 0.07, blue: 0.16), Color(red: 0.12, green: 0.1, blue: 0.24)])
                // Neon rim (drawn inset so it stays inside the card).
                gc.stroke(rrect(base.insetBy(dx: u * 0.022, dy: u * 0.022), u * 0.028),
                          with: .color(Nova.pink), style: StrokeStyle(lineWidth: max(1.5, u * 0.014)))
                text("+2", at: CGPoint(x: base.midX + 2, y: base.midY - u * 0.05 + 2), size: u * 0.19, color: Nova.pink.opacity(0.55))
                text("+2", at: CGPoint(x: base.midX, y: base.midY - u * 0.05), size: u * 0.19, color: Nova.amber)
                // Reverse arrows under the number.
                var arrows = Path()
                for dir in [-1.0, 1.0] {
                    let ay = base.midY + u * 0.10
                    arrows.move(to: CGPoint(x: base.midX + CGFloat(dir) * u * 0.085, y: ay))
                    arrows.addCurve(to: CGPoint(x: base.midX - CGFloat(dir) * u * 0.085, y: ay + u * 0.045),
                                    control1: CGPoint(x: base.midX, y: ay - u * 0.02), control2: CGPoint(x: base.midX, y: ay + u * 0.075))
                }
                stroke(arrows, color: Nova.cyan, width: u * 0.016)
            } else {
                card(base, colors: backs[ang] ?? [Nova.pink, Nova.violet], angle: 0, face: false)
            }
        }
        // Wild card in front, left, multicolour quadrants.
        let wild = CGRect(x: X(0.08), y: Y(0.54), width: w * 0.20, height: h * 0.34)
        card(wild, colors: [Color(red: 0.08, green: 0.08, blue: 0.17), Color(red: 0.13, green: 0.11, blue: 0.25)], angle: -14)
        let old = gc.transform
        gc.translateBy(x: wild.midX, y: wild.midY)
        gc.rotate(by: .degrees(-14))
        gc.translateBy(x: -wild.midX, y: -wild.midY)
        let qw = wild.width * 0.36, qh = wild.height * 0.3
        let quads: [(CGFloat, CGFloat, Color)] = [
            (0.14, 0.16, Nova.pink), (0.52, 0.16, Nova.amber), (0.14, 0.52, Nova.cyan), (0.52, 0.52, Color(red: 0.2, green: 0.95, blue: 0.6)),
        ]
        for (fx, fy, col) in quads {
            let qr = CGRect(x: wild.minX + wild.width * fx, y: wild.minY + wild.height * fy, width: qw, height: qh)
            tile(qr, rad: u * 0.018, colors: [col.mix(with: .white, by: 0.2), col], depth: u * 0.012)
        }
        gc.transform = old
        sparkle(P(0.88, 0.18), r: u * 0.032, color: Nova.pink, opacity: 0.9)
        sparkle(P(0.14, 0.30), r: u * 0.026, color: Nova.cyan, opacity: 0.85)
    }
}
