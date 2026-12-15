import SwiftUI
import AVFoundation

/// Cold-launch brand intro: native SwiftUI animation built from the official logo layers
/// (brand_* assets cut from the artwork) + native stars, halo, planet glow and orbiting rings.
/// The original sound (Resources/novameet_intro.m4a) is baked on the same timeline.
struct NovaIntroView: View {
    var onFinish: () -> Void

    /// Shared with brand/make_intro_sound.py — keep both in sync.
    enum Timing {
        static let halo = 0.15
        static let planet = 0.50
        static let letter = 0.95      // "ting"
        static let crownStart = 1.10
        static let crownLand = 1.48   // two notes
        static let rings = 1.20
        static let wordmark = 2.25    // notification chime
        static let tagline = 2.75
        static let end = 3.95
        static let reducedEnd = 1.6
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var start = Date()
    @State private var haloOn = false
    @State private var planetOn = false
    @State private var letterOn = false
    @State private var flash = false
    @State private var crownOn = false
    @State private var crownLanded = false
    @State private var ringsOn = false
    @State private var wordOn = false
    @State private var shine: CGFloat = -0.6
    @State private var taglineOn = false
    @State private var finished = false

    // Layout in source-artwork pixels (official logo is 1254 px); lockup box = x 115…1155, y 60…940.
    private let box = CGSize(width: 1040, height: 880)
    private let origin = CGPoint(x: 115, y: 60)
    private let planetCenter = CGPoint(x: 620, y: 522)

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width * 0.9 / box.width, geo.size.height * 0.62 / box.height, 0.44)
            ZStack {
                Color.black.ignoresSafeArea()
                StarField(animated: !reduceMotion, start: start)
                    .ignoresSafeArea()
                lockup(scale: s)
                    .frame(width: box.width * s, height: box.height * s)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.47)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }   // tap to skip
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("NovaMeet. Meet beyond borders.")
        .accessibilityAddTraits(.isImage)
        .task { await run() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { LaunchSound.shared.stop() }
        }
    }

    // MARK: - Lockup

    @ViewBuilder
    private func lockup(scale s: CGFloat) -> some View {
        let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: (x - origin.x) * s, y: (y - origin.y) * s) }
        let pc = p(planetCenter.x, planetCenter.y)
        ZStack {
            // 2. Halo electric blue + violet
            ZStack {
                Circle().fill(Nova.blue.opacity(0.55)).frame(width: 620 * s).blur(radius: 90 * s)
                    .offset(x: -70 * s)
                Circle().fill(Nova.violet.opacity(0.45)).frame(width: 520 * s).blur(radius: 90 * s)
                    .offset(x: 110 * s, y: 40 * s)
            }
            .position(pc)
            .opacity(haloOn ? 1 : 0)
            .scaleEffect(haloOn ? 1 : 0.6)

            // 3. Planet glow (native) — the planet's body emerges before the letter sharpens
            Circle()
                .fill(RadialGradient(colors: [Nova.cyan.opacity(0.55), Nova.blue.opacity(0.45), Nova.violet.opacity(0.25), .clear],
                                     center: .init(x: 0.42, y: 0.38), startRadius: 0, endRadius: 280 * s))
                .overlay(Circle().strokeBorder(Nova.cyan.opacity(0.55), lineWidth: 3 * s).blur(radius: 2 * s))
                .frame(width: 540 * s, height: 540 * s)
                .position(pc)
                .opacity(planetOn ? (letterOn ? 0.35 : 1) : 0)
                .scaleEffect(planetOn ? 1 : 0.4)

            // Rings behind
            OrbitRings(animated: !reduceMotion, start: start, front: false)
                .frame(width: 900 * s, height: 250 * s)
                .rotationEffect(.degrees(-11))
                .position(pc.applying(.init(translationX: 0, y: 30 * s)))
                .opacity(ringsOn ? 1 : 0)

            // 4. Planet + N + rings artwork
            Image("brand_emblem")
                .resizable().interpolation(.high)
                .frame(width: 870 * s, height: 430 * s)
                .position(p(625, 515))
                .opacity(letterOn ? 1 : 0)
                .scaleEffect(letterOn ? 1 : 0.82)
                .blur(radius: letterOn ? 0 : 14 * s)

            // Flash synced with the "ting"
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.9), Nova.cyan.opacity(0.4), .clear], center: .center, startRadius: 0, endRadius: 200 * s))
                .frame(width: 400 * s, height: 400 * s)
                .position(pc)
                .opacity(flash ? 0.9 : 0)
                .scaleEffect(flash ? 1.15 : 0.5)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)

            // Rings in front
            OrbitRings(animated: !reduceMotion, start: start, front: true)
                .frame(width: 900 * s, height: 250 * s)
                .rotationEffect(.degrees(-11))
                .position(pc.applying(.init(translationX: 0, y: 30 * s)))
                .opacity(ringsOn ? 1 : 0)

            // 5. Crown descends and lands on the N
            Image("brand_crown")
                .resizable().interpolation(.high)
                .frame(width: 320 * s, height: 252 * s)
                .position(p(630, 186))
                .offset(y: crownOn ? 0 : -150 * s)
                .opacity(crownOn ? 1 : 0)
                .shadow(color: Nova.cyan.opacity(crownLanded ? 0.7 : 0), radius: 24 * s)
            SparkleBurst(active: crownLanded, size: 260 * s)
                .position(p(630, 300))

            // 7. NOVAMEET metallic wordmark with light sweep
            Image("brand_wordmark")
                .resizable().interpolation(.high)
                .frame(width: 1040 * s, height: 150 * s)
                .overlay {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.28)
                            .rotationEffect(.degrees(14))
                            .offset(x: shine * g.size.width)
                    }
                    .mask(Image("brand_wordmark").resizable())
                    .blendMode(.plusLighter)
                }
                .position(p(635, 817))
                .opacity(wordOn ? 1 : 0)
                .offset(y: wordOn ? 0 : 16 * s)
                .blur(radius: wordOn ? 0 : 6 * s)

            // 8. MEET BEYOND BORDERS
            Image("brand_tagline")
                .resizable().interpolation(.high)
                .frame(width: 885 * s, height: 47 * s)
                .position(p(627, 916))
                .opacity(taglineOn ? 1 : 0)
                .scaleEffect(x: taglineOn ? 1 : 0.9, y: 1)
        }
    }

    // MARK: - Sequence

    private func run() async {
        start = Date()
        LaunchSound.shared.playIfEnabled()

        if reduceMotion {
            withAnimation(.easeOut(duration: 0.4)) {
                haloOn = true; planetOn = true; letterOn = true; crownOn = true
                ringsOn = true; wordOn = true; taglineOn = true
            }
            await wait(until: Timing.reducedEnd)
            finish()
            return
        }

        await wait(until: Timing.halo)
        withAnimation(.easeOut(duration: 0.8)) { haloOn = true }
        await wait(until: Timing.planet)
        withAnimation(.easeOut(duration: 0.55)) { planetOn = true }
        await wait(until: Timing.letter)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) { letterOn = true }
        withAnimation(.easeOut(duration: 0.18)) { flash = true }
        Haptics.soft()
        try? await Task.sleep(for: .milliseconds(180))
        withAnimation(.easeIn(duration: 0.45)) { flash = false }
        await wait(until: Timing.crownStart)
        withAnimation(.spring(duration: 0.42, bounce: 0.28)) { crownOn = true }
        await wait(until: Timing.rings)
        withAnimation(.easeOut(duration: 0.6)) { ringsOn = true }
        await wait(until: Timing.crownLand)
        crownLanded = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        await wait(until: Timing.wordmark)
        withAnimation(.easeOut(duration: 0.55)) { wordOn = true }
        withAnimation(.easeInOut(duration: 1.0).delay(0.15)) { shine = 1.2 }
        await wait(until: Timing.tagline)
        withAnimation(.easeOut(duration: 0.6)) { taglineOn = true }
        await wait(until: Timing.end)
        finish()
    }

    private func wait(until second: Double) async {
        let remaining = second - Date().timeIntervalSince(start)
        if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        LaunchSound.shared.fadeOut()
        onFinish()
    }
}

// MARK: - Native layers

/// Deterministic twinkling star field (Canvas, only alive while the intro is on screen).
private struct StarField: View {
    var animated: Bool
    var start: Date

    private static let stars: [(x: Double, y: Double, r: Double, speed: Double, phase: Double)] = {
        var g = SeededRandom(seed: 42)
        return (0..<110).map { _ in (g.next(), g.next(), 0.4 + g.next() * 1.3, 0.8 + g.next() * 2.4, g.next() * 6.28) }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            Canvas { gc, size in
                let fadeIn = min(1, max(0, t / 0.6))
                for s in Self.stars {
                    let tw = animated ? 0.35 + 0.65 * abs(sin(t * s.speed + s.phase)) : 0.8
                    let rect = CGRect(x: s.x * size.width - s.r, y: s.y * size.height - s.r, width: s.r * 2, height: s.r * 2)
                    gc.fill(Path(ellipseIn: rect), with: .color(.white.opacity(tw * fadeIn * 0.9)))
                }
            }
        }
        .background(
            RadialGradient(colors: [Nova.bg, .black], center: .center, startRadius: 40, endRadius: 600)
        )
        .allowsHitTesting(false)
    }
}

/// Thin glowing orbits with a travelling comet; drawn as back or front half around the planet.
private struct OrbitRings: View {
    var animated: Bool
    var start: Date
    var front: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !animated)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            let half: ClosedRange<Double> = front ? 0...0.5 : 0.5...1
            ZStack {
                ring(t: t, half: half, colors: [Nova.cyan, Nova.blue, Nova.violet], speed: 0.42, scale: 1.0, line: 2.2)
                ring(t: t, half: half, colors: [Nova.violet, Nova.pink, Nova.cyan], speed: 0.3, scale: 0.86, line: 1.4)
            }
        }
        .allowsHitTesting(false)
    }

    private func ring(t: Double, half: ClosedRange<Double>, colors: [Color], speed: Double, scale: CGFloat, line: CGFloat) -> some View {
        let spin = Angle.degrees(t * 360 * speed)
        let comet = (t * speed).truncatingRemainder(dividingBy: 1)
        let from = max(comet, half.lowerBound)
        let to = min(comet + 0.1, half.upperBound)
        return ZStack {
            Ellipse().trim(from: half.lowerBound, to: half.upperBound)
                .stroke(AngularGradient(colors: colors + [colors[0]], center: .center, angle: spin), lineWidth: line)
                .opacity(front ? 0.8 : 0.45)
            Ellipse().trim(from: half.lowerBound, to: half.upperBound)
                .stroke(AngularGradient(colors: colors + [colors[0]], center: .center, angle: spin), lineWidth: line * 5)
                .blur(radius: 6).opacity(0.35)
            if to > from {
                Ellipse().trim(from: from, to: to)
                    .stroke(.white, style: StrokeStyle(lineWidth: line * 1.6, lineCap: .round))
                    .shadow(color: colors[0], radius: 6)
            }
        }
        .scaleEffect(scale)
    }
}

/// Little star burst when the crown lands.
private struct SparkleBurst: View {
    var active: Bool
    var size: CGFloat
    @State private var go = false

    var body: some View {
        ZStack {
            ForEach(0..<10, id: \.self) { i in
                let a = Double(i) / 10 * 2 * .pi
                Image(systemName: "sparkle")
                    .font(.system(size: size * (i.isMultiple(of: 2) ? 0.07 : 0.045)))
                    .foregroundStyle(i.isMultiple(of: 3) ? Nova.violet : Nova.cyan)
                    .offset(x: go ? cos(a) * size * 0.55 : 0, y: go ? sin(a) * size * 0.22 : 0)
                    .opacity(go ? 0 : (active ? 1 : 0))
                    .scaleEffect(go ? 0.4 : 1)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: active) { _, on in
            guard on else { return }
            withAnimation(.easeOut(duration: 0.8)) { go = true }
        }
    }
}

private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

// MARK: - Sound

/// Plays the bundled launch signature. Uses the `.ambient` category: it obeys the Silent switch,
/// the volume buttons and never interrupts the user's music.
@MainActor
final class LaunchSound {
    static let shared = LaunchSound()
    static let settingKey = "novameet.launchSoundEnabled"

    private var player: AVAudioPlayer?

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.settingKey) as? Bool ?? true
    }

    func playIfEnabled() {
        guard isEnabled, let url = Bundle.main.url(forResource: "novameet_intro", withExtension: "m4a") else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: url)
            p.volume = 0.8
            p.prepareToPlay()
            p.play()
            player = p
        } catch {
            print("[NovaMeet] launch sound unavailable: \(error)")
        }
    }

    func fadeOut() {
        guard let p = player, p.isPlaying else { player = nil; return }
        p.setVolume(0, fadeDuration: 0.35)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            self.stop()
        }
    }

    func stop() {
        player?.stop()
        player = nil
    }
}
