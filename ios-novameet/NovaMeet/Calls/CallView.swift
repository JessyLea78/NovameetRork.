import SwiftUI
import UIKit
import WebRTC

/// Full-screen call: remote video (or the caller's portrait on neon), local preview, controls.
struct CallView: View {
    @Environment(CallManager.self) private var calls
    @State private var pulse = false
    @State private var previewOffset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero

    private var showRemoteVideo: Bool {
        calls.isVideo && calls.remoteVideo != nil && calls.remoteCameraOn && calls.phase == .connected
    }

    var body: some View {
        ZStack {
            background
            if !showRemoteVideo { portrait }
            VStack(spacing: 0) {
                header
                if let notice = calls.notice { noticeBanner(notice) }
                Spacer()
                controls
            }
            .padding(.horizontal, 20)
            if calls.isVideo && calls.cameraOn, let local = calls.localVideo, calls.phase != .incoming {
                localPreview(local)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(showRemoteVideo)
        .onAppear { pulse = true }
        .animation(.easeInOut(duration: 0.3), value: calls.phase)
        .animation(.easeInOut(duration: 0.3), value: showRemoteVideo)
    }

    // MARK: Background

    @ViewBuilder
    private var background: some View {
        if showRemoteVideo {
            VideoTrackView(track: calls.remoteVideo, mirror: false, fill: true)
                .ignoresSafeArea()
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 180).ignoresSafeArea()
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 260).ignoresSafeArea()
                }
                .transition(.opacity)
        } else {
            ZStack {
                Nova.bg
                RemoteImage(url: calls.peer?.avatarURL) { Color.clear }
                    .blur(radius: 60)
                    .opacity(0.45)
                    .scaleEffect(1.3)
                NovaBackground(intensity: 0.8)
                RadialGradient(colors: [Nova.violet.opacity(0.25), .clear], center: .center, startRadius: 20, endRadius: 420)
            }
            .ignoresSafeArea()
        }
    }

    private var portrait: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                if isRinging {
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .strokeBorder(i.isMultiple(of: 2) ? Nova.cyan.opacity(0.5) : Nova.violet.opacity(0.5), lineWidth: 1.5)
                            .frame(width: 170, height: 170)
                            .scaleEffect(pulse ? 1.9 : 1)
                            .opacity(pulse ? 0 : 0.9)
                            .animation(.easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(i) * 0.8), value: pulse)
                    }
                }
                Avatar(url: calls.peer?.avatarURL, name: calls.peerName, size: 150)
                    .overlay(Circle().strokeBorder(Nova.gradient, lineWidth: 3))
                    .shadow(color: Nova.cyan.opacity(0.5), radius: 24, x: -6)
                    .shadow(color: Nova.violet.opacity(0.5), radius: 24, x: 6)
                if calls.isVideo && calls.phase == .connected && !calls.remoteCameraOn {
                    Label("Caméra désactivée", systemImage: "video.slash.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .glass(14)
                        .offset(y: 110)
                }
            }
            Spacer()
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var isRinging: Bool { calls.phase == .calling || calls.phase == .incoming }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: calls.isVideo ? "video.fill" : "phone.fill").font(.caption)
                Text(calls.isVideo ? "Appel vidéo NovaMeet" : "Appel vocal NovaMeet")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(Nova.secondary)
            HStack(spacing: 6) {
                Text(calls.peerName.isEmpty ? "NovaMeet" : calls.peerName)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let peer = calls.peer, peer.placeName != nil { Text(peer.flag).font(.title2) }
            }
            statusLine
            if calls.phase == .connected && !calls.remoteMicOn {
                Label("Micro coupé", systemImage: "mic.slash.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Nova.danger.opacity(0.35), in: Capsule())
            }
        }
        .padding(.top, 16)
        .shadow(color: .black.opacity(0.4), radius: 6)
    }

    @ViewBuilder
    private var statusLine: some View {
        switch calls.phase {
        case .calling:
            Text("Appel en cours…").font(.subheadline).foregroundStyle(Nova.cyan)
        case .incoming:
            Text(calls.isVideo ? "Appel vidéo entrant" : "Appel vocal entrant").font(.subheadline).foregroundStyle(Nova.cyan)
        case .connecting:
            HStack(spacing: 6) { ProgressView().controlSize(.small).tint(Nova.cyan); Text("Connexion…") }
                .font(.subheadline).foregroundStyle(Nova.cyan)
        case .reconnecting:
            HStack(spacing: 6) { ProgressView().controlSize(.small).tint(Nova.pink); Text("Reconnexion…") }
                .font(.subheadline).foregroundStyle(Nova.pink)
        case .connected:
            if let start = calls.connectedAt {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").font(.caption2)
                        Text(Self.duration(ctx.date.timeIntervalSince(start))).monospacedDigit()
                    }
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                }
                .accessibilityLabel("Appel en cours, chiffré")
            }
        case .ended(let reason):
            Text(reason).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
        }
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Nova.cyan)
            Text(text).font(.footnote).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { calls.clearNotice() } label: { Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(Nova.secondary) }
                .accessibilityLabel("Masquer")
        }
        .padding(12)
        .glass(16)
        .padding(.top, 12)
        .transition(.opacity)
    }

    // MARK: Controls

    @ViewBuilder
    private var controls: some View {
        switch calls.phase {
        case .incoming:
            HStack {
                bigButton(label: "Refuser", icon: "phone.down.fill", fill: AnyShapeStyle(Nova.danger)) { calls.decline() }
                Spacer()
                bigButton(label: "Répondre", icon: calls.isVideo ? "video.fill" : "phone.fill",
                          fill: AnyShapeStyle(LinearGradient(colors: [Color(red: 0.13, green: 0.82, blue: 0.48), Nova.cyan], startPoint: .topLeading, endPoint: .bottomTrailing))) {
                    calls.accept()
                }
                .symbolEffect(.bounce, options: .repeat(.continuous), value: pulse)
            }
            .padding(.horizontal, 30)
            .padding(.bottom, 40)
        case .ended:
            Button { calls.hangUpFromUI() } label: {
                Text("Fermer").font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 54).glass(27)
            }
            .buttonStyle(PressableStyle())
            .padding(.bottom, 30)
        default:
            VStack(spacing: 22) {
                HStack(spacing: 18) {
                    toggle(icon: calls.muted ? "mic.slash.fill" : "mic.fill", label: calls.muted ? "Réactiver le micro" : "Couper le micro", on: calls.muted) { calls.toggleMute() }
                    toggle(icon: calls.speakerOn ? "speaker.wave.3.fill" : "speaker.fill", label: "Haut-parleur", on: calls.speakerOn) { calls.toggleSpeaker() }
                    if calls.isVideo {
                        toggle(icon: calls.cameraOn ? "video.fill" : "video.slash.fill", label: calls.cameraOn ? "Couper la caméra" : "Activer la caméra", on: !calls.cameraOn) { calls.toggleCamera() }
                        toggle(icon: "arrow.triangle.2.circlepath.camera.fill", label: "Changer de caméra", on: false) { calls.switchCamera() }
                            .disabled(!calls.canSwitchCamera)
                            .opacity(calls.canSwitchCamera ? 1 : 0.4)
                    }
                }
                Button { calls.hangUpFromUI() } label: {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 28, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 76, height: 76)
                        .background(Nova.danger, in: Circle())
                        .shadow(color: Nova.danger.opacity(0.6), radius: 16)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Raccrocher")
            }
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
            .glass(36)
            .padding(.bottom, 12)
        }
    }

    private func toggle(icon: String, label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(on ? Nova.bg : .white)
                .frame(width: 60, height: 60)
                .background(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.14)), in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func bigButton(label: String, icon: String, fill: AnyShapeStyle, action: @escaping () -> Void) -> some View {
        Button(action: { Haptics.tap(); action() }) {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 78, height: 78)
                    .background(fill, in: Circle())
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                Text(label).font(.subheadline.weight(.medium)).foregroundStyle(.white)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    // MARK: Local preview

    private func localPreview(_ track: RTCVideoTrack) -> some View {
        GeometryReader { geo in
            VideoTrackView(track: track, mirror: true, fill: true)
                .frame(width: 112, height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
                .offset(x: previewOffset.width + drag.width, y: previewOffset.height + drag.height)
                .gesture(
                    DragGesture()
                        .updating($drag) { v, s, _ in s = v.translation }
                        .onEnded { v in
                            // Snap to the nearest side.
                            let x = previewOffset.width + v.translation.width
                            let y = previewOffset.height + v.translation.height
                            let maxX = geo.size.width - 112 - 32
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                previewOffset = CGSize(width: x < -maxX / 2 ? -maxX : 0,
                                                       height: min(max(y, 0), geo.size.height - 160 - 260))
                            }
                        }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 120)
                .padding(.trailing, 16)
        }
        .transition(.scale.combined(with: .opacity))
        .accessibilityLabel("Votre caméra")
    }
}

/// Renders a WebRTC video track with Metal.
struct VideoTrackView: UIViewRepresentable {
    let track: RTCVideoTrack?
    var mirror: Bool
    var fill: Bool

    final class Coordinator { var track: RTCVideoTrack? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> RTCMTLVideoView {
        let view = RTCMTLVideoView()
        view.videoContentMode = fill ? .scaleAspectFill : .scaleAspectFit
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ view: RTCMTLVideoView, context: Context) {
        if context.coordinator.track !== track {
            context.coordinator.track?.remove(view)
            track?.add(view)
            context.coordinator.track = track
        }
        view.transform = mirror ? CGAffineTransform(scaleX: -1, y: 1) : .identity
    }

    static func dismantleUIView(_ view: RTCMTLVideoView, coordinator: Coordinator) {
        coordinator.track?.remove(view)
        coordinator.track = nil
    }
}

/// Shows the call above everything (sheets included) in its own window.
@MainActor
enum CallWindow {
    private static var window: UIWindow?

    static func update(presented: Bool, calls: CallManager) {
        if presented {
            guard window == nil,
                  let scene = UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
            else { return }
            let host = UIHostingController(rootView: CallView().environment(calls))
            host.view.backgroundColor = UIColor(Nova.bg)
            let w = UIWindow(windowScene: scene)
            w.rootViewController = host
            w.windowLevel = .alert + 1
            w.overrideUserInterfaceStyle = .dark
            w.alpha = 0
            w.makeKeyAndVisible()
            UIView.animate(withDuration: 0.25) { w.alpha = 1 }
            window = w
        } else if let w = window {
            window = nil
            UIView.animate(withDuration: 0.25, animations: { w.alpha = 0 }) { _ in
                w.isHidden = true
                w.rootViewController = nil
            }
        }
    }
}
