import SwiftUI

// MARK: - NovaGames 2.5D visual kit
//
// Shared, render-only building blocks for every board: a grained board surface with depth,
// bevelled tiles, glossy 2.5D tokens, 3D keys and a few motion helpers. Nothing here knows about
// rules or networking, so solo and online games get the same look.

/// Deterministic film grain drawn once per size. Rasterised so it costs nothing while the board animates.
struct GameGrain: View, Equatable {
    var opacity: Double = 0.07
    var density: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
            func next() -> CGFloat {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return CGFloat((seed >> 33) % 10_000) / 10_000
            }
            let count = Int(size.width * size.height / 26 * density)
            var light = Path(), dark = Path()
            for k in 0..<min(count, 9000) {
                let r = CGRect(x: next() * size.width, y: next() * size.height, width: 1.1, height: 1.1)
                if k % 2 == 0 { light.addRect(r) } else { dark.addRect(r) }
            }
            ctx.fill(light, with: .color(.white.opacity(opacity)))
            ctx.fill(dark, with: .color(.black.opacity(opacity * 1.8)))
        }
        .allowsHitTesting(false)
        .drawingGroup()
        .accessibilityHidden(true)
    }
}

/// A board that sits on the table: thick rim, lit top edge, grain, inner shadow and a soft contact shadow.
struct GameBoardSurface: ViewModifier {
    var radius: CGFloat = 22
    var tint: Color = Nova.blue
    var depth: CGFloat = 7
    var fill: [Color]? = nil
    var material: GameMaterial? = nil

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(LinearGradient(colors: fill ?? [Color(red: 0.08, green: 0.1, blue: 0.2), Color(red: 0.04, green: 0.05, blue: 0.11)],
                                              startPoint: .top, endPoint: .bottom))
                    GameGrain(opacity: 0.06).clipShape(shape)
                    if let material { GameMaterialTexture(material: material).clipShape(shape) }
                    RadialGradient(colors: [tint.opacity(0.22), .clear], center: .top, startRadius: 4, endRadius: 320)
                        .clipShape(shape)
                }
            }
            // Inner shadow: dark rim inside the play area.
            .overlay {
                shape.strokeBorder(Color.black.opacity(0.55), lineWidth: 6)
                    .blur(radius: 5)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
            // Bevel: light on top, shade at the bottom.
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.35), tint.opacity(0.55), Color.black.opacity(0.6)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1.6)
                .allowsHitTesting(false)
            }
            // Thickness under the board.
            .background {
                shape.fill(LinearGradient(colors: [tint.opacity(0.55), Color.black.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                    .offset(y: depth)
            }
            .shadow(color: tint.opacity(0.32), radius: 22, y: 6)
            .shadow(color: .black.opacity(0.6), radius: 10, y: depth + 6)
            .padding(.bottom, depth)
    }
}

extension View {
    /// Raised, grained board surface for NovaGames.
    func gameBoard(radius: CGFloat = 22, tint: Color = Nova.blue, depth: CGFloat = 7, fill: [Color]? = nil, material: GameMaterial? = nil) -> some View {
        modifier(GameBoardSurface(radius: radius, tint: tint, depth: depth, fill: fill, material: material))
    }

    /// Board dressed with a game's own theme (palette + material texture).
    func themedBoard(_ kind: GameKind, radius: CGFloat = 22, depth: CGFloat = 7) -> some View {
        gameBoard(radius: radius, tint: kind.theme.boardTint, depth: depth, fill: kind.theme.boardFill, material: kind.theme.material)
    }

    /// Bevelled tile: gradient face, lit top-left edge, shaded bottom edge and a small depth.
    func bevelTile(radius: CGFloat, colors: [Color], depth: CGFloat = 3, glow: Color? = nil, lit: Bool = true) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background {
                ZStack {
                    shape.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    if lit {
                        shape.fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
                            .padding(1.5)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0.05), .black.opacity(0.45)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
                    .allowsHitTesting(false)
            }
            .background {
                shape.fill(Color.black.opacity(0.55)).offset(y: depth)
            }
            .shadow(color: (glow ?? .clear).opacity(glow == nil ? 0 : 0.55), radius: 10)
    }

    /// Glossy diagonal highlight, as on lacquered cards and tiles.
    func specularSheen(radius: CGFloat, strength: Double = 0.28) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(stops: [
                    .init(color: .white.opacity(strength), location: 0),
                    .init(color: .white.opacity(strength * 0.25), location: 0.32),
                    .init(color: .clear, location: 0.48),
                    .init(color: .clear, location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                .blendMode(.screen)
                .allowsHitTesting(false)
        }
    }

    /// Short vertical hop every time `trigger` changes (pawns jumping between cells).
    func hop<T: Equatable>(on trigger: T, height: CGFloat) -> some View {
        keyframeAnimator(initialValue: HopValue(), trigger: trigger) { view, v in
            view
                .scaleEffect(x: v.squash, y: 2 - v.squash, anchor: .bottom)
                .offset(y: -v.lift)
        } keyframes: { _ in
            KeyframeTrack(\.lift) {
                CubicKeyframe(height, duration: 0.17)
                CubicKeyframe(0, duration: 0.17)
                SpringKeyframe(0, duration: 0.15, spring: .bouncy)
            }
            KeyframeTrack(\.squash) {
                CubicKeyframe(0.92, duration: 0.08)
                CubicKeyframe(1, duration: 0.2)
                CubicKeyframe(1.12, duration: 0.06)
                SpringKeyframe(1, duration: 0.2, spring: .bouncy)
            }
        }
    }

    /// Quick pop (scale up then settle) every time `trigger` changes.
    func pop<T: Equatable>(on trigger: T, amount: CGFloat = 1.14) -> some View {
        keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, s in
            view.scaleEffect(s)
        } keyframes: { _ in
            CubicKeyframe(amount, duration: 0.09)
            SpringKeyframe(1, duration: 0.28, spring: .bouncy)
        }
    }
}

struct HopValue {
    var lift: CGFloat = 0
    var squash: CGFloat = 1
}

/// Glossy 2.5D game token: coloured edge (thickness), domed face, rings, specular highlight, contact shadow.
struct Token25D: View {
    let color: Color
    var size: CGFloat
    var highlight = false
    var crowned = false
    var rings = true

    var body: some View {
        let edge = size * 0.1
        ZStack {
            // Contact shadow.
            Ellipse().fill(Color.black.opacity(0.55))
                .frame(width: size * 0.95, height: size * 0.5)
                .blur(radius: size * 0.06)
                .offset(y: size * 0.32)
            // Edge / thickness.
            Circle().fill(LinearGradient(colors: [color.mix(with: .black, by: 0.35), color.mix(with: .black, by: 0.7)],
                                         startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
                .offset(y: edge)
            // Face.
            Circle()
                .fill(RadialGradient(colors: [color.mix(with: .white, by: 0.55), color, color.mix(with: .black, by: 0.3)],
                                     center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.62))
                .frame(width: size, height: size)
            if rings {
                Circle().strokeBorder(Color.black.opacity(0.22), lineWidth: max(1, size * 0.05))
                    .frame(width: size * 0.7, height: size * 0.7)
                Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: max(0.6, size * 0.02))
                    .frame(width: size * 0.62, height: size * 0.62)
            }
            if crowned {
                Image(systemName: "crown.fill")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.6), Nova.amber], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.5), radius: 1, y: 1)
                    .shadow(color: Nova.amber.opacity(0.8), radius: 4)
            }
            // Specular highlight.
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.5, height: size * 0.26)
                .offset(x: -size * 0.12, y: -size * 0.25)
                .blendMode(.screen)
            if highlight {
                Circle().strokeBorder(Color.white, lineWidth: max(1.5, size * 0.06))
                    .frame(width: size + 4, height: size + 4)
                    .shadow(color: color, radius: 6)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(highlight ? 0.85 : 0.35), radius: highlight ? 9 : 4)
        .compositingGroup()
    }
}

/// Board-game pawn in the shape of a skittle: round head, flared body, base and shadow.
struct PawnPiece: View {
    let color: Color
    var size: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            Ellipse().fill(Color.black.opacity(0.55))
                .frame(width: size * 0.9, height: size * 0.3)
                .blur(radius: size * 0.05)
                .offset(y: size * 0.1)
            PawnShape()
                .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.35), color, color.mix(with: .black, by: 0.45)],
                                     startPoint: .leading, endPoint: .trailing))
                .overlay(PawnShape().stroke(Color.black.opacity(0.35), lineWidth: max(0.6, size * 0.03)))
                .overlay(alignment: .topLeading) {
                    Ellipse().fill(Color.white.opacity(0.75))
                        .frame(width: size * 0.16, height: size * 0.12)
                        .offset(x: size * 0.36, y: size * 0.1)
                }
                .frame(width: size * 0.78, height: size)
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(0.6), radius: 4)
    }
}

struct PawnShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        let headR = w * 0.27
        p.addEllipse(in: CGRect(x: r.midX - headR, y: r.minY, width: headR * 2, height: headR * 2))
        p.move(to: CGPoint(x: r.midX - w * 0.13, y: r.minY + headR * 1.7))
        p.addQuadCurve(to: CGPoint(x: r.minX + w * 0.06, y: r.maxY - h * 0.1),
                       control: CGPoint(x: r.midX - w * 0.14, y: r.minY + h * 0.68))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - h * 0.03))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - h * 0.03), control: CGPoint(x: r.midX, y: r.maxY + h * 0.06))
        p.addLine(to: CGPoint(x: r.maxX - w * 0.06, y: r.maxY - h * 0.1))
        p.addQuadCurve(to: CGPoint(x: r.midX + w * 0.13, y: r.minY + headR * 1.7),
                       control: CGPoint(x: r.midX + w * 0.14, y: r.minY + h * 0.68))
        p.closeSubpath()
        return p
    }
}

/// Key with a physical base that sinks when pressed.
struct Key3DStyle: ButtonStyle {
    var radius: CGFloat = 10
    var colors: [Color]
    var depth: CGFloat = 4
    var glow: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return configuration.label
            .background {
                ZStack {
                    shape.fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                    shape.fill(LinearGradient(colors: [.white.opacity(0.2), .clear], startPoint: .top, endPoint: .center)).padding(1)
                }
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .black.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .offset(y: pressed ? depth * 0.8 : 0)
            .background {
                shape.fill(LinearGradient(colors: [(colors.last ?? .black).mix(with: .black, by: 0.55), .black.opacity(0.85)],
                                          startPoint: .top, endPoint: .bottom))
                    .offset(y: depth)
            }
            .shadow(color: (glow ?? .clear).opacity(glow == nil ? 0 : 0.5), radius: pressed ? 4 : 9)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: pressed)
            .padding(.bottom, depth)
    }
}

/// Offset transition used to drop pieces from above.
struct DropOffset: ViewModifier {
    var y: CGFloat
    func body(content: Content) -> some View { content.offset(y: y) }
}

extension AnyTransition {
    /// Piece falls in from `distance` points above its slot; removal fades out.
    static func dropIn(_ distance: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: DropOffset(y: -distance), identity: DropOffset(y: 0)),
                    removal: .opacity.combined(with: .scale(scale: 0.6)))
    }
}

/// Repeating soft pulse used only while something is highlighted (winning cells).
struct WinPulse: ViewModifier {
    var active: Bool
    var color: Color
    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([false, true]) { v, on in
                v.scaleEffect(on ? 1.08 : 1)
                    .shadow(color: color.opacity(on ? 1 : 0.5), radius: on ? 14 : 6)
            } animation: { _ in .easeInOut(duration: 0.55) }
        } else {
            content
        }
    }
}

extension View {
    func winPulse(_ active: Bool, color: Color) -> some View { modifier(WinPulse(active: active, color: color)) }
}
