import SwiftUI
import AVFoundation
import Combine

/// NovaWorld is not built yet: this screen is an honest, immersive teaser.
/// Layers (bottom to top): permanent planet image -> adaptive dimming/blur -> intro video (first visit only,
/// played once) -> title, badge, description and glass cards -> navigation.
struct NovaWorldView: View {
    private enum Stage { case loading, playing, final }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: Stage = .loading
    @State private var intro = NovaWorldIntroPlayer()
    @State private var muted = false
    @State private var treated = false      // dimming / blur / halos applied after the video
    @State private var revealed = 0         // staggered appearance of title, badge, text, cards
    @State private var scrollY: CGFloat = 0
    @State private var pulse = false

    private let pillars: [(String, String, String)] = [
        ("globe.europe.africa.fill", "Explorer le monde", "Découvrez des personnes et des lieux par pays et par ville."),
        ("person.3.fill", "Espaces communautaires", "Rejoignez des cercles autour de vos passions."),
        ("sparkles", "Événements Nova", "Rencontres et sorties partagées, en ligne et près de chez vous."),
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                planetBackground(size: geo.size)

                if stage != .final {
                    NovaWorldVideoLayer(player: intro.player)
                        .background(Color.black)
                        .ignoresSafeArea()
                        .opacity(stage == .playing ? 1 : 0)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }

                if stage == .final {
                    content(size: geo.size)
                        .transition(.opacity)
                }

                if stage != .final { introControls }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Nova.bg.ignoresSafeArea())
        .navigationTitle("NovaWorld")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .onAppear { start(); MiniNova.trigger(.novaWorld) }
        .onDisappear { intro.stop() }
        .onReceive(intro.events) { event in
            switch event {
            case .ready: if stage == .loading { withAnimation(.easeInOut(duration: 0.4)) { stage = .playing } }
            case .finished, .failed: finish()
            }
        }
    }

    // MARK: Layers

    /// Permanent background: extended blurred colours + the official image, never scrolled away.
    private func planetBackground(size: CGSize) -> some View {
        let wide = size.width > 700
        let w = wide ? size.width * 1.05 : size.width * 1.3
        let h = w / 1.5
        let minX = min(0, size.width - w)
        let x = max(minX, min(0, size.width / 2 - w * 0.45))
        let dim = treated ? min(1, 0.35 + scrollY / 420) : 0
        let parallax = -min(60, max(0, scrollY)) * 0.12

        return ZStack(alignment: .topLeading) {
            Nova.bg
            // extension of the picture's colours to fill portrait screens
            Image("novaworld_planet")
                .resizable().scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 38)
                .saturation(1.2)
                .opacity(0.55)
                .clipped()
            // sharp official image
            Image("novaworld_planet")
                .resizable()
                .frame(width: w, height: h)
                .offset(x: x, y: size.height * (wide ? 0.04 : 0.07) + parallax)
                .mask(
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: w, height: h)
                        .offset(x: x, y: size.height * (wide ? 0.04 : 0.07) + parallax)
                )
                .accessibilityLabel("NovaWorld : un avatar devant la planète et ses villes")
            // localized blur behind the text area only
            Image("novaworld_planet")
                .resizable().scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 22)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.38), .init(color: .black, location: 0.7)], startPoint: .top, endPoint: .bottom))
                .opacity(treated ? 0.85 : 0)
            // blue / violet / black readability gradient + vignette
            LinearGradient(stops: [
                .init(color: .clear, location: 0.3),
                .init(color: Nova.violet.opacity(0.18 * dim), location: 0.55),
                .init(color: Nova.bg.opacity(0.78 * dim), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [.clear, .black.opacity(treated ? 0.45 : 0)], center: .center, startRadius: size.width * 0.35, endRadius: size.height * 0.75)
            // soft pulsing neon halos
            Circle().fill(Nova.cyan.opacity(0.18)).frame(width: 260).blur(radius: 60)
                .offset(x: -80, y: size.height * 0.2).opacity(treated ? (pulse ? 0.9 : 0.4) : 0)
            Circle().fill(Nova.pink.opacity(0.16)).frame(width: 240).blur(radius: 60)
                .offset(x: size.width - 140, y: size.height * 0.34).opacity(treated ? (pulse ? 0.4 : 0.9) : 0)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1.4), value: treated)
        .animation(.easeOut(duration: 0.3), value: scrollY)
        .allowsHitTesting(false)
    }

    private func content(size: CGSize) -> some View {
        let wide = size.width > 700
        return ScrollView {
            VStack(spacing: 22) {
                // leaves the avatar and the planet visible
                Color.clear.frame(height: size.height * (wide ? 0.4 : 0.36))

                VStack(spacing: 12) {
                    Text("NOVAWORLD")
                        .font(.system(size: wide ? 52 : 38, weight: .heavy, design: .rounded))
                        .tracking(4)
                        .foregroundStyle(.white)
                        .shadow(color: Nova.cyan.opacity(0.9), radius: 14)
                        .shadow(color: Nova.violet.opacity(0.8), radius: 30)
                        .minimumScaleFactor(0.7).lineLimit(1)
                        .opacity(revealed >= 1 ? 1 : 0).offset(y: revealed >= 1 ? 0 : 16)
                    Text("Bientôt disponible")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(LinearGradient(colors: [Nova.cyan, Nova.violet, Nova.pink], startPoint: .leading, endPoint: .trailing), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                        .shadow(color: Nova.violet.opacity(0.7), radius: 14)
                        .opacity(revealed >= 2 ? 1 : 0).offset(y: revealed >= 2 ? 0 : 12)
                    Text("Un nouvel univers NovaMeet est en préparation. Il n'est pas encore ouvert : nous vous préviendrons dans l'app dès son lancement.")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.85), radius: 6, y: 1)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .opacity(revealed >= 3 ? 1 : 0).offset(y: revealed >= 3 ? 0 : 12)
                }
                .frame(maxWidth: 560)

                VStack(spacing: 12) {
                    ForEach(Array(pillars.enumerated()), id: \.offset) { i, p in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: p.0)
                                .font(.title3)
                                .foregroundStyle(LinearGradient(colors: [Nova.cyan, Nova.violet], startPoint: .top, endPoint: .bottom))
                                .frame(width: 34, height: 34)
                                .background(.white.opacity(0.08), in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text(p.1).font(.headline).foregroundStyle(.white)
                                Text(p.2).font(.subheadline).foregroundStyle(.white.opacity(0.82))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .background(.ultraThinMaterial.opacity(0.7), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(LinearGradient(colors: [Nova.cyan.opacity(0.75), Nova.blue.opacity(0.25), Nova.violet.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                        )
                        .shadow(color: Nova.violet.opacity(0.25), radius: 14, y: 6)
                        .accessibilityElement(children: .combine)
                        .opacity(revealed >= 4 + i ? 1 : 0).offset(y: revealed >= 4 + i ? 0 : 24)
                    }
                }
                .frame(maxWidth: 560)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, new in
            scrollY = new
        }
        .scrollIndicators(.hidden)
    }

    private var introControls: some View {
        VStack {
            HStack {
                if stage == .playing {
                    Button { muted.toggle(); intro.player.isMuted = muted } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel(muted ? "Activer le son" : "Couper le son")
                }
                Spacer()
                Button { Haptics.tap(); finish() } label: {
                    Text("Passer")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(height: 40)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                }
                .accessibilityLabel("Passer l'introduction")
            }
            .padding(.horizontal, 16).padding(.top, 8)
            Spacer()
        }
    }

    // MARK: Flow

    private func start() {
        stage = .loading
        treated = false
        revealed = 0
        if reduceMotion { finish(); return }
        intro.start(muted: muted)
    }

    private func finish() {
        guard stage != .final else { return }
        intro.stop()
        withAnimation(.easeInOut(duration: 0.9)) { stage = .final }
        withAnimation(.easeInOut(duration: 1.4)) { treated = true }
        Task {
            for step in 1...6 {
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 260))
                withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { revealed = step }
            }
        }
        if !reduceMotion {
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

// MARK: - Player

/// Plays the official montage once, respects the Silent switch (ambient session) and always reports an outcome
/// so the screen never stays blocked by a video error.
@MainActor
final class NovaWorldIntroPlayer {
    enum Event { case ready, finished, failed }

    let player = AVPlayer()
    let events = PassthroughSubject<Event, Never>()
    private var bag = Set<AnyCancellable>()
    private var timeout: Task<Void, Never>?
    private var done = false

    func start(muted: Bool) {
        stop()
        done = false
        guard let url = Bundle.main.url(forResource: "novaworld_presentation", withExtension: "mp4") else {
            events.send(.failed); return
        }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .moviePlayback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: url)
        player.isMuted = muted
        player.actionAtItemEnd = .pause
        player.replaceCurrentItem(with: item)

        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self, !self.done else { return }
            if status == .readyToPlay { self.timeout?.cancel(); self.events.send(.ready); self.player.play() }
            if status == .failed { self.complete(.failed) }
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.complete(.finished) }.store(in: &bag)
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.complete(.failed) }
        }
    }

    func stop() {
        done = true
        timeout?.cancel()
        bag.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    private func complete(_ e: Event) {
        guard !done else { return }
        done = true
        timeout?.cancel()
        events.send(e)
    }
}

private struct NovaWorldVideoLayer: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {
        uiView.playerLayer.player = player
    }
}
