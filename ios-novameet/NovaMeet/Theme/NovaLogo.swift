import SwiftUI

/// The validated NovaMeet mark: chrome N + crown (transparent, no plate behind it)
/// with real orbiting cyan / blue / violet rings that pass behind and in front of the letter.
struct NovaMark: View {
    var size: CGFloat = 200
    var animated: Bool = true

    private struct Ring {
        let colors: [Color]
        let tilt: Double
        let widthFactor: CGFloat
        let heightFactor: CGFloat
        let speed: Double
        let phase: Double
        let line: CGFloat
    }

    private var rings: [Ring] {
        [
            Ring(colors: [Nova.cyan, Nova.blue, Nova.violet], tilt: -14, widthFactor: 1.18, heightFactor: 0.30, speed: 0.22, phase: 0, line: 0.022),
            Ring(colors: [Nova.blue, Nova.cyan], tilt: -6, widthFactor: 1.02, heightFactor: 0.22, speed: 0.31, phase: 0.4, line: 0.012),
            Ring(colors: [Nova.violet, Nova.pink, Nova.blue], tilt: -22, widthFactor: 1.08, heightFactor: 0.36, speed: 0.17, phase: 0.75, line: 0.010),
        ]
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1/60, paused: !animated)) { ctx in
            let t = animated ? ctx.date.timeIntervalSinceReferenceDate : 0
            let float = CGFloat(sin(t * 1.2)) * size * 0.012
            ZStack {
                // Back halves of the orbits
                ForEach(0..<rings.count, id: \.self) { i in
                    orbit(rings[i], t: t, front: false)
                }
                Image("nova_mark")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .shadow(color: Nova.cyan.opacity(0.35), radius: size * 0.05)
                    .offset(y: float)
                // Front halves of the orbits
                ForEach(0..<rings.count, id: \.self) { i in
                    orbit(rings[i], t: t, front: true)
                }
                particles(t: t)
            }
            .frame(width: size * 1.3, height: size)
        }
        .accessibilityElement()
        .accessibilityLabel("Logo NovaMeet")
    }

    @ViewBuilder
    private func orbit(_ ring: Ring, t: Double, front: Bool) -> some View {
        let w = size * ring.widthFactor
        let h = size * ring.heightFactor
        let spin = Angle.degrees(t * 40 * ring.speed * 3)
        let gradient = AngularGradient(colors: ring.colors + [ring.colors[0]], center: .center, angle: spin)
        let comet = (t * ring.speed + ring.phase).truncatingRemainder(dividingBy: 1)
        let range: ClosedRange<Double> = front ? 0...0.5 : 0.5...1
        let cometFrom = max(comet, range.lowerBound)
        let cometTo = min(comet + 0.12, range.upperBound)

        ZStack {
            Ellipse()
                .trim(from: range.lowerBound, to: range.upperBound)
                .stroke(gradient, style: StrokeStyle(lineWidth: size * ring.line, lineCap: .round))
                .opacity(front ? 0.95 : 0.55)
                .blur(radius: front ? 0 : 0.6)
            Ellipse()
                .trim(from: range.lowerBound, to: range.upperBound)
                .stroke(gradient, style: StrokeStyle(lineWidth: size * ring.line * 3.5, lineCap: .round))
                .blur(radius: size * 0.03)
                .opacity(0.45)
            if cometTo > cometFrom {
                Ellipse()
                    .trim(from: cometFrom, to: cometTo)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: size * ring.line * 1.4, lineCap: .round))
                    .shadow(color: ring.colors[0], radius: size * 0.03)
                    .shadow(color: .white, radius: size * 0.01)
            }
        }
        .frame(width: w, height: h)
        .rotationEffect(.degrees(ring.tilt))
        .offset(y: size * 0.16)
    }

    private func particles(t: Double) -> some View {
        Canvas { gc, canvasSize in
            for i in 0..<14 {
                let fi = Double(i)
                let a = t * (0.3 + fi.truncatingRemainder(dividingBy: 3) * 0.1) + fi * 0.9
                let rx = canvasSize.width * 0.48
                let ry = canvasSize.height * 0.2
                let x = canvasSize.width / 2 + CGFloat(cos(a)) * rx * CGFloat(0.6 + (fi.truncatingRemainder(dividingBy: 4)) * 0.1)
                let y = canvasSize.height * 0.66 + CGFloat(sin(a)) * ry - CGFloat(cos(a)) * ry * 0.4
                let r = CGFloat(0.8 + (fi.truncatingRemainder(dividingBy: 3)) * 0.6) * size / 200
                let twinkle = 0.4 + 0.6 * abs(sin(t * 2 + fi))
                let c: Color = i % 3 == 0 ? Nova.violet : (i % 3 == 1 ? Nova.cyan : .white)
                gc.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(c.opacity(twinkle)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Full brand lockup from the official logo: crown + planet + N, NOVAMEET wordmark, slogan.
struct NovaLogo: View {
    var markSize: CGFloat = 170
    var showSlogan: Bool = true

    var body: some View {
        let width = markSize * 1.55
        VStack(spacing: markSize * 0.05) {
            Image("brand_mark")
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: width * 0.84)
                .shadow(color: Nova.blue.opacity(0.35), radius: markSize * 0.12)
            Image("brand_wordmark")
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: width)
            if showSlogan {
                Image("brand_tagline")
                    .resizable().interpolation(.high).scaledToFit()
                    .frame(width: width * 0.85)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("NovaMeet. Meet beyond borders.")
    }
}

/// Compact header lockup used on Home / Videos.
struct NovaHeaderMark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image("brand_mark")
                .resizable().interpolation(.high).scaledToFit()
                .frame(height: 44)
            Text("NovaMeet")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: true, vertical: false)
        }
        .layoutPriority(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("NovaMeet")
    }
}
