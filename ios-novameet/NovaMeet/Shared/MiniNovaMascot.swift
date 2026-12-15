import SwiftUI

/// Expression de la mascotte Mini Nova.
enum MiniNovaExpression: Sendable {
    case happy
    case thinking
    case party
}

/// Mini Nova — mascotte originale dessinée en vectoriel SwiftUI (Shapes/Canvas,
/// aucune image, aucun symbole SF) : petit être futuriste au corps rond en
/// dégradé bleu → violet NovaMeet, grands yeux brillants qui clignent,
/// antenne étoile lumineuse, joues lumineuses, flottement et petit rebond.
/// Coupée/réduite avec `accessibilityReduceMotion`, etiquetée pour VoiceOver.
struct MiniNovaMascot: View {
    var size: CGFloat = 56
    var expression: MiniNovaExpression = .happy

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
            // Flottement doux + rebond léger (jamais cumulés avec Reduce Motion).
            let floatY = reduceMotion ? 0 : sin(t * 1.7) * size * 0.035
            let bounce = reduceMotion ? 0 : max(0, sin(t * 3.4)) * size * 0.012
            let blinkPhase = t.truncatingRemainder(dividingBy: 4.2)
            let blinking = !reduceMotion && blinkPhase < 0.12
            let starGlow = reduceMotion ? 0.75 : 0.55 + 0.3 * (0.5 + 0.5 * sin(t * 2.6))

            ZStack {
                // Ombre portée au sol (s'atténue quand la mascotte flotte).
                Ellipse()
                    .fill(Color.black.opacity(reduceMotion ? 0.28 : 0.22))
                    .frame(width: size * 0.52, height: size * 0.12)
                    .offset(y: size * 0.46)

                // Petits bras.
                Capsule()
                    .fill(LinearGradient(colors: [Nova.blue, Nova.violet], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.13, height: size * 0.34)
                    .rotationEffect(.degrees(28))
                    .offset(x: -size * 0.44, y: size * 0.16)
                Capsule()
                    .fill(LinearGradient(colors: [Nova.blue, Nova.violet], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.13, height: size * 0.34)
                    .rotationEffect(.degrees(expression == .party ? -52 : -28))
                    .offset(x: size * 0.44, y: expression == .party ? size * 0.06 : size * 0.16)

                // Corps rond.
                Circle()
                    .fill(LinearGradient(colors: [Nova.blue, Nova.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size * 0.86, height: size * 0.86)
                    .overlay(
                        Circle().strokeBorder(.white.opacity(0.35), lineWidth: max(1, size * 0.02))
                    )
                    .shadow(color: Nova.violet.opacity(0.45), radius: size * 0.12, y: size * 0.05)

                // Reflet du corps.
                Ellipse()
                    .fill(.white.opacity(0.28))
                    .frame(width: size * 0.34, height: size * 0.18)
                    .rotationEffect(.degrees(-22))
                    .offset(x: -size * 0.16, y: -size * 0.24)

                // Joues lumineuses.
                Circle().fill(Nova.pink.opacity(0.75))
                    .frame(width: size * 0.17, height: size * 0.17)
                    .blur(radius: size * 0.045)
                    .offset(x: -size * 0.27, y: size * 0.13)
                Circle().fill(Nova.pink.opacity(0.75))
                    .frame(width: size * 0.17, height: size * 0.17)
                    .blur(radius: size * 0.045)
                    .offset(x: size * 0.27, y: size * 0.13)

                // Grands yeux brillants (clignement : hauteur écrasée).
                HStack(spacing: size * 0.24) {
                    eye(blinking: blinking)
                    eye(blinking: blinking)
                }
                .offset(y: -size * 0.05)

                // Bouche selon l'expression.
                mouth
                    .offset(y: size * 0.17)

                // Petits pieds.
                Capsule().fill(Nova.violet)
                    .frame(width: size * 0.2, height: size * 0.09)
                    .offset(x: -size * 0.17, y: size * 0.43)
                Capsule().fill(Nova.violet)
                    .frame(width: size * 0.2, height: size * 0.09)
                    .offset(x: size * 0.17, y: size * 0.43)

                // Antenne à étoile lumineuse (étoile dessinée, pas un symbole).
                VStack(spacing: size * 0.015) {
                    MiniNovaStar()
                        .fill(Nova.amber.opacity(starGlow))
                        .frame(width: size * 0.3, height: size * 0.3)
                        .shadow(color: Nova.amber.opacity(starGlow), radius: size * 0.09)
                    Capsule()
                        .fill(Nova.cyan.opacity(0.9))
                        .frame(width: size * 0.045, height: size * 0.17)
                }
                .offset(y: -size * 0.56)
            }
            .frame(width: size * 1.15, height: size * 1.2)
            .offset(y: floatY - bounce)
            .rotationEffect(.degrees(reduceMotion ? 0 : sin(t * 1.7) * 1.2))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mini Nova, votre guide NovaMeet")
    }

    @ViewBuilder
    private func eye(blinking: Bool) -> some View {
        ZStack {
            Capsule()
                .fill(Color.white)
                .frame(width: size * 0.15, height: blinking ? size * 0.02 : size * 0.21)
            if !blinking {
                Circle()
                    .fill(Color(red: 0.05, green: 0.08, blue: 0.2))
                    .frame(width: size * 0.1, height: size * 0.14)
                Circle()
                    .fill(.white)
                    .frame(width: size * 0.04, height: size * 0.04)
                    .offset(x: size * 0.025, y: -size * 0.04)
                if expression == .party {
                    Circle()
                        .fill(.white.opacity(0.85))
                        .frame(width: size * 0.025, height: size * 0.025)
                        .offset(x: -size * 0.03, y: size * 0.035)
                }
            }
        }
    }

    @ViewBuilder
    private var mouth: some View {
        switch expression {
        case .happy:
            Path { p in
                p.addArc(center: CGPoint(x: size * 0.575, y: size * 0.62),
                         radius: size * 0.09, startAngle: .degrees(25),
                         endAngle: .degrees(155), clockwise: false)
            }
            .stroke(Color.white, style: StrokeStyle(lineWidth: max(1.5, size * 0.035), lineCap: .round))
            .frame(width: size * 1.15, height: size * 1.2)
        case .thinking:
            Capsule()
                .fill(Color.white)
                .frame(width: size * 0.16, height: max(1.5, size * 0.035))
                .offset(x: size * 0.06)
        case .party:
            ZStack {
                Capsule().fill(Color.white)
                    .frame(width: size * 0.2, height: size * 0.13)
                Capsule().fill(Nova.pink.opacity(0.85))
                    .frame(width: size * 0.12, height: size * 0.06)
                    .offset(y: size * 0.025)
            }
        }
    }
}

/// Étoile à cinq branches dessinée en chemin (antenne de la mascotte).
private struct MiniNovaStar: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.45
        for i in 0..<10 {
            let radius = i.isMultiple(of: 2) ? outer : inner
            let angle = CGFloat(i) * .pi / 5 - .pi / 2
            let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }
}
