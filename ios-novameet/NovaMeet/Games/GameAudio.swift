import AVFoundation
import Foundation
import SwiftUI
import UIKit

/// Original NovaGames sound effects, synthesised on the device (no third-party audio, nothing to license).
/// Ambient category: the silent switch mutes them, other audio keeps playing, and they never play during a call.
final class GameSFX {
    static let shared = GameSFX()

    enum Effect: CaseIterable {
        case tap, move, flip, score, win, lose, error, dice
        /// Mission B additions: per-game synthesised cues (same synth, no assets).
        case drop, capture, merge, clash, deal, tick, eat, stroke, roulette, hop
    }

    private let engine = AVAudioEngine()
    private var nodes: [AVAudioPlayerNode] = []
    private var nextNode = 0
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private var lastPlayed: [Effect: CFTimeInterval] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var ready = false

    private init() {}

    /// Plays an effect when the player allows game sounds.
    @MainActor func play(_ effect: Effect) {
        let s = SoundCenter.shared
        guard s.enabled, s.games, UIApplicationStateProbe.isActive else { return }
        fire(effect)
    }

    /// Settings preview: ignores the preference but still respects calls.
    func preview(_ effect: Effect) { fire(effect) }

    private func fire(_ effect: Effect) {
        guard !CallManager.shared.isPresented else { return }
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playAndRecord else { return }
        let now = CACurrentMediaTime()
        let gap: CFTimeInterval = effect == .tap ? 0.045 : 0.08
        if let last = lastPlayed[effect], now - last < gap { return }
        lastPlayed[effect] = now
        if session.category != .ambient {
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
        try? session.setActive(true)
        guard prepare() else { return }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        guard let buffer = buffers[effect] ?? makeBuffer(effect) else { return }
        buffers[effect] = buffer
        let node = nodes[nextNode]
        nextNode = (nextNode + 1) % nodes.count
        node.stop()
        node.scheduleBuffer(buffer, at: nil, options: [])
        node.play()
    }

    private func prepare() -> Bool {
        if ready { return true }
        for _ in 0..<4 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: format)
            nodes.append(n)
        }
        engine.mainMixerNode.outputVolume = 0.55
        engine.prepare()
        ready = true
        return true
    }

    private func makeBuffer(_ effect: Effect) -> AVAudioPCMBuffer? {
        let samples = GameSynth.render(effect)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let ch = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = AVAudioFrameCount(samples.count)
        for i in 0..<samples.count { ch[i] = samples[i] }
        return buf
    }
}

/// Tiny additive synthesiser for the NovaGames palette of sounds.
nonisolated enum GameSynth {
    static let rate: Double = 44_100

    struct Note { var freq: Double; var start: Double; var length: Double; var gain: Double = 1; var glide: Double = 0; var wave: Wave = .sine }
    enum Wave { case sine, triangle, square, noise }

    static func render(_ effect: GameSFX.Effect) -> [Float] {
        switch effect {
        case .tap:
            return mix([Note(freq: 1320, start: 0, length: 0.035, gain: 0.5, wave: .triangle)])
        case .move:
            return mix([Note(freq: 520, start: 0, length: 0.08, gain: 0.55, glide: 260, wave: .triangle)])
        case .flip:
            return mix([
                Note(freq: 0, start: 0, length: 0.05, gain: 0.25, wave: .noise),
                Note(freq: 990, start: 0.01, length: 0.06, gain: 0.35, glide: 300),
            ])
        case .score:
            return mix([
                Note(freq: 660, start: 0, length: 0.07, gain: 0.5),
                Note(freq: 880, start: 0.06, length: 0.07, gain: 0.5),
                Note(freq: 1320, start: 0.12, length: 0.12, gain: 0.45),
            ])
        case .win:
            let seq: [Double] = [523.25, 659.25, 783.99, 1046.5]
            var n = seq.enumerated().map { Note(freq: $1, start: Double($0) * 0.1, length: 0.18, gain: 0.45, wave: .triangle) }
            n.append(Note(freq: 1046.5, start: 0.4, length: 0.55, gain: 0.35))
            n.append(Note(freq: 1567.98, start: 0.42, length: 0.5, gain: 0.18))
            return mix(n)
        case .lose:
            return mix([
                Note(freq: 440, start: 0, length: 0.16, gain: 0.4, wave: .triangle),
                Note(freq: 349.23, start: 0.15, length: 0.16, gain: 0.4, wave: .triangle),
                Note(freq: 261.63, start: 0.3, length: 0.4, gain: 0.4, glide: -40, wave: .triangle),
            ])
        case .error:
            return mix([
                Note(freq: 180, start: 0, length: 0.08, gain: 0.3, wave: .square),
                Note(freq: 150, start: 0.1, length: 0.1, gain: 0.3, wave: .square),
            ])
        case .dice:
            return mix((0..<5).map { Note(freq: 0, start: Double($0) * 0.055, length: 0.03, gain: 0.35 - Double($0) * 0.04, wave: .noise) }
                       + [Note(freq: 740, start: 0.29, length: 0.08, gain: 0.35, wave: .triangle)])
        case .drop: // Connect 4 token landing: soft thud + short knock.
            return mix([
                Note(freq: 170, start: 0, length: 0.09, gain: 0.6, glide: -70, wave: .triangle),
                Note(freq: 0, start: 0, length: 0.03, gain: 0.3, wave: .noise),
                Note(freq: 340, start: 0.015, length: 0.05, gain: 0.3, wave: .triangle),
            ])
        case .capture: // Checkers / dominoes take: snap + falling tone.
            return mix([
                Note(freq: 0, start: 0, length: 0.035, gain: 0.45, wave: .noise),
                Note(freq: 920, start: 0.01, length: 0.14, gain: 0.4, glide: -520, wave: .triangle),
            ])
        case .merge: // 2048 fusion: two rising harmonics.
            return mix([
                Note(freq: 523.25, start: 0, length: 0.09, gain: 0.4),
                Note(freq: 1046.5, start: 0.05, length: 0.13, gain: 0.4),
            ])
        case .clash: // RPS hands colliding: burst + wooden knock.
            return mix([
                Note(freq: 0, start: 0, length: 0.05, gain: 0.5, wave: .noise),
                Note(freq: 240, start: 0.005, length: 0.08, gain: 0.5, glide: -90, wave: .square),
            ])
        case .deal: // Cards / dominoes dealt: three soft flicks.
            return mix((0..<3).map { Note(freq: 0, start: Double($0) * 0.07, length: 0.03, gain: 0.32, wave: .noise) })
        case .tick: // Final countdown seconds (Quiz / Petit Bac).
            return mix([Note(freq: 1980, start: 0, length: 0.025, gain: 0.32, wave: .triangle)])
        case .eat: // Snake swallowing a gem: quick chirp up.
            return mix([Note(freq: 680, start: 0, length: 0.11, gain: 0.45, glide: 560, wave: .triangle)])
        case .stroke: // Hangman chalk stroke / letter draw.
            return mix([
                Note(freq: 0, start: 0, length: 0.09, gain: 0.22, wave: .noise),
                Note(freq: 300, start: 0.01, length: 0.07, gain: 0.18, glide: 120, wave: .triangle),
            ])
        case .roulette: // Petit Bac letter spin: accelerating ticks.
            return mix((0..<6).map { i in
                Note(freq: 1500 - Double(i) * 120, start: Double(i) * Double(i + 1) * 0.012, length: 0.025, gain: 0.26, wave: .triangle)
            })
        case .hop: // Pawn jumping a cell (Ludo / Serpents & Échelles).
            return mix([Note(freq: 420, start: 0, length: 0.09, gain: 0.35, glide: 380, wave: .sine)])
        }
    }

    static func mix(_ notes: [Note]) -> [Float] {
        let total = notes.map { $0.start + $0.length }.max() ?? 0.05
        let count = Int((total + 0.02) * rate)
        var out = [Float](repeating: 0, count: count)
        var seed: UInt32 = 0x9E3779B9
        for note in notes {
            let s0 = Int(note.start * rate)
            let len = Int(note.length * rate)
            var phase = 0.0
            for i in 0..<len where s0 + i < count {
                let t = Double(i) / Double(len)
                let f = note.freq + note.glide * t
                phase += 2 * .pi * f / rate
                let v: Double
                switch note.wave {
                case .sine: v = sin(phase)
                case .triangle: v = 2 / .pi * asin(sin(phase))
                case .square: v = sin(phase) >= 0 ? 0.6 : -0.6
                case .noise:
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    v = Double(seed >> 8) / Double(1 << 24) * 2 - 1
                }
                // Fast attack, exponential decay: soft, click-free edges.
                let attack = min(1, Double(i) / (0.004 * rate))
                let env = attack * exp(-4.2 * t) * (1 - pow(t, 8))
                out[s0 + i] += Float(v * env * note.gain)
            }
        }
        return out.map { max(-1, min(1, $0 * 0.8)) }
    }
}

/// Haptic + sound for game actions (used only inside game screens).
@MainActor
enum GameFeedback {
    static func tap() { Haptics.tap(); GameSFX.shared.play(.move) }
    static func soft() { Haptics.soft(); GameSFX.shared.play(.tap) }
    static func success() { Haptics.success(); GameSFX.shared.play(.score) }
    static func error() { Haptics.error(); GameSFX.shared.play(.error) }
    static func drop() { Haptics.tap(); GameSFX.shared.play(.drop) }
    static func capture() { Haptics.success(); GameSFX.shared.play(.capture) }
    static func merge() { GameSFX.shared.play(.merge) }
    static func clash() { Haptics.success(); GameSFX.shared.play(.clash) }
    static func deal() { GameSFX.shared.play(.deal) }
    static func tick() { GameSFX.shared.play(.tick) }
    static func eat() { GameSFX.shared.play(.eat) }
    static func stroke() { GameSFX.shared.play(.stroke) }
    static func roulette() { GameSFX.shared.play(.roulette) }
    static func hop() { Haptics.soft(); GameSFX.shared.play(.hop) }
}

/// Richer victory confetti: a centre burst, two delayed side cannons and a
/// slow top rain — three shapes (rects, dots, streamers) with flutter and
/// drag, all deterministic (pieces are generated once, not re-rolled per
/// frame) and sized from the canvas width so it scales to iPad. With Reduce
/// Motion on it draws a single frozen frame instead of animating.
struct NeonConfetti: View {
    var colors: [Color]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var pieces: [Piece]

    private struct Piece {
        var ox, oy, vx, vy, delay, spin, phase, flutter, size, gravity: Double
        var color: Color
        var shape: Int // 0 = rect, 1 = dot, 2 = streamer
    }

    init(colors: [Color] = [Nova.cyan, Nova.blue, Nova.violet, Nova.pink, Nova.amber, Nova.mint]) {
        self.colors = colors.isEmpty ? [.white] : colors
        _pieces = State(initialValue: Self.makePieces(colors: colors))
    }

    var body: some View {
        Group {
            if reduceMotion {
                Canvas { gc, size in draw(gc, size: size, t: 0.7, frozen: true) }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { ctx in
                    Canvas { gc, size in draw(gc, size: size, t: ctx.date.timeIntervalSince(start), frozen: false) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ gc: GraphicsContext, size: CGSize, t: Double, frozen: Bool) {
        let duration = 3.4
        guard size.width > 0, size.height > 0, t < duration else { return }
        let fade = frozen ? 0.9 : max(0, min(1, (duration - t) / 0.8)) * min(1, t / 0.08 + 0.15)
        for p in pieces {
            let lt = t - p.delay
            guard lt > 0 else { continue }
            // Horizontal travel with drag: integral of vx·e^(−0.6t).
            let travel = (1 - exp(-0.6 * lt)) / 0.6
            let fx = p.ox + p.vx * travel + sin(lt * p.flutter + p.phase) * 0.012 * (0.4 + lt * 0.3)
            let fy = p.oy + p.vy * lt + 0.5 * p.gravity * lt * lt
            guard (-0.12...1.12).contains(fx), (-0.12...1.12).contains(fy) else { continue }
            let s = max(3, size.width * p.size)
            var g = gc
            g.translateBy(x: fx * size.width, y: fy * size.height)
            g.rotate(by: .radians(p.spin * lt + p.phase))
            g.opacity = fade
            switch p.shape {
            case 1:
                g.fill(Path(ellipseIn: CGRect(x: -s / 2, y: -s / 2, width: s, height: s)), with: .color(p.color))
            case 2:
                g.fill(Path(roundedRect: CGRect(x: -s * 0.18, y: -s * 1.1, width: s * 0.36, height: s * 2.2), cornerRadius: s * 0.18),
                       with: .color(p.color))
            default:
                g.fill(Path(roundedRect: CGRect(x: -s / 2, y: -s * 0.28, width: s, height: s * 0.56), cornerRadius: max(1, s * 0.12)),
                       with: .color(p.color))
            }
        }
    }

    private static func makePieces(colors: [Color]) -> [Piece] {
        let palette = colors.isEmpty ? [Nova.cyan] : colors
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double((seed >> 33) % 10_000) / 10_000
        }
        func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
        var out: [Piece] = []
        func add(ox: Double, oy: Double, vx: Double, vy: Double, delay: Double, gravity: Double, forceShape: Int? = nil) {
            out.append(Piece(ox: ox, oy: oy, vx: vx, vy: vy, delay: delay,
                             spin: range(-9, 9), phase: range(0, 2 * .pi), flutter: range(2.5, 6),
                             size: range(0.013, 0.032), gravity: gravity,
                             color: palette[Int(range(0, Double(palette.count - 1)).rounded())],
                             shape: forceShape ?? Int(range(0, 2.99))))
        }
        // Centre burst.
        for _ in 0..<64 {
            add(ox: range(0.35, 0.65), oy: 0.55, vx: range(-0.5, 0.5), vy: range(-1.2, -0.55), delay: 0, gravity: 0.85)
        }
        // Left / right cannons, slightly delayed.
        for _ in 0..<22 {
            add(ox: 0.04, oy: 0.98, vx: range(0.15, 0.5), vy: range(-1.4, -0.8), delay: range(0.12, 0.3), gravity: 0.9)
            add(ox: 0.96, oy: 0.98, vx: range(-0.5, -0.15), vy: range(-1.4, -0.8), delay: range(0.2, 0.38), gravity: 0.9)
        }
        // Slow streamer rain from the top.
        for _ in 0..<26 {
            add(ox: range(0.05, 0.95), oy: range(-0.04, 0.04), vx: range(-0.05, 0.05),
                vy: range(0.05, 0.14), delay: range(0.35, 0.95), gravity: 0.06, forceShape: 2)
        }
        return out
    }
}

/// Perspective neon grid that gives every board a stage to sit on.
struct GameStageBackdrop: View {
    var tints: [Color] = [Nova.cyan, Nova.violet]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            if !reduceMotion { GameAuroraOrbs(tints: tints) }
            gridLayer
        }
    }

    private var gridLayer: some View {
        Canvas { gc, size in
            let horizon = size.height * 0.62
            let vanish = CGPoint(x: size.width / 2, y: horizon)
            var lines = Path()
            for i in -8...8 {
                lines.move(to: vanish)
                lines.addLine(to: CGPoint(x: size.width / 2 + CGFloat(i) * size.width / 5, y: size.height))
            }
            var y = horizon
            var step: CGFloat = 6
            while y < size.height {
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
                y += step
                step *= 1.35
            }
            gc.stroke(lines, with: .linearGradient(Gradient(colors: [(tints.first ?? Nova.cyan).opacity(0), (tints.last ?? Nova.violet).opacity(0.22)]),
                                                     startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: size.height)),
                      lineWidth: 0.8)
            // Vignette keeps the eye on the board.
            gc.fill(Path(CGRect(origin: .zero, size: size)),
                    with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.45)]),
                                          center: CGPoint(x: size.width / 2, y: size.height * 0.45),
                                          startRadius: size.width * 0.35, endRadius: size.height * 0.75))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}


/// Slow drifting glow orbs behind every board (30 fps, paused when the view is off screen).
struct GameAuroraOrbs: View {
    var tints: [Color] = [Nova.cyan, Nova.violet]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                let c0 = tints.first ?? Nova.cyan, c1 = tints.last ?? Nova.violet
                let orbs: [(Color, Double, Double, Double)] = [(c0, 0.0, 0.30, 0.22), (c1, 2.1, 0.70, 0.30), (c0, 4.2, 0.55, 0.12)]
                for (color, phase, fx, fy) in orbs {
                    let x = size.width * (fx + 0.12 * sin(t * 0.25 + phase))
                    let y = size.height * (fy + 0.08 * cos(t * 0.21 + phase))
                    let r = size.width * 0.55
                    gc.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                            with: .radialGradient(Gradient(colors: [color.opacity(0.16), .clear]),
                                                  center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
