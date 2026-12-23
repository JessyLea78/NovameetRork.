import SwiftUI
import UIKit

enum Nova {
    static let bg = Color(red: 7/255, green: 10/255, blue: 20/255)          // #070A14
    static let surface = Color(red: 16/255, green: 21/255, blue: 40/255)    // #101528
    static let cyan = Color(red: 0, green: 191/255, blue: 1)                // #00BFFF
    static let blue = Color(red: 58/255, green: 123/255, blue: 1)           // #3A7BFF
    static let violet = Color(red: 176/255, green: 38/255, blue: 1)         // #B026FF
    static let pink = Color(red: 1, green: 46/255, blue: 166/255)           // #FF2EA6
    static let secondary = Color(red: 154/255, green: 168/255, blue: 208/255) // #9AA8D0
    static let danger = Color(red: 1, green: 92/255, blue: 122/255)
    static let amber = Color(red: 1, green: 191/255, blue: 51/255)          // #FFBF33 game accent
    static let mint = Color(red: 51/255, green: 242/255, blue: 153/255)     // #33F299 game accent
    /// Founder spaces only (OWNER and founders): black and gold.
    static let founderBg = Color(red: 9/255, green: 11/255, blue: 23/255)       // #090B17
    static let founderGold = Color(red: 234/255, green: 198/255, blue: 106/255) // #EAC66A
    static let founderCard = Color(red: 25/255, green: 27/255, blue: 41/255)    // #191B29

    static let gradient = LinearGradient(colors: [cyan, blue, violet], startPoint: .leading, endPoint: .trailing)
    static let ringGradient = AngularGradient(colors: [cyan, blue, violet, pink, cyan], center: .center)
    static let metal = LinearGradient(
        colors: [Color(red: 0.95, green: 0.96, blue: 0.97), Color(red: 0.66, green: 0.69, blue: 0.74), Color(red: 0.43, green: 0.46, blue: 0.52)],
        startPoint: .top, endPoint: .bottom
    )
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

/// Deep-space background with drifting neon halos and light streaks.
struct NovaBackground: View {
    var intensity: Double = 1
    var body: some View {
        TimelineView(.animation(minimumInterval: 1/30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                gc.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Nova.bg))
                let halos: [(Color, CGFloat, CGFloat, CGFloat, Double)] = [
                    (Nova.blue, 0.1, 0.12, 0.9, 0.0),
                    (Nova.violet, 0.95, 0.75, 0.85, 2.0),
                    (Nova.cyan, 0.2, 0.95, 0.6, 4.0),
                ]
                for (color, x, y, r, phase) in halos {
                    let dx = CGFloat(sin(t * 0.15 + phase)) * 30
                    let dy = CGFloat(cos(t * 0.12 + phase)) * 24
                    let radius = size.width * r
                    let center = CGPoint(x: size.width * x + dx, y: size.height * y + dy)
                    gc.fill(
                        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                        with: .radialGradient(Gradient(colors: [color.opacity(0.28 * intensity), .clear]), center: center, startRadius: 0, endRadius: radius)
                    )
                }
                // Light streaks
                for i in 0..<3 {
                    let fi = CGFloat(i)
                    var p = Path()
                    let shift = CGFloat(sin(t * 0.2 + Double(i))) * 20
                    p.move(to: CGPoint(x: size.width * (0.55 + fi * 0.2) + shift, y: -20))
                    p.addQuadCurve(to: CGPoint(x: size.width * (1.1 + fi * 0.1), y: size.height * (0.35 + fi * 0.15)),
                                   control: CGPoint(x: size.width * (0.75 + fi * 0.15), y: size.height * 0.15))
                    let c = i == 1 ? Nova.violet : Nova.cyan
                    gc.stroke(p, with: .color(c.opacity(0.35 * intensity)), style: StrokeStyle(lineWidth: 1.4))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct GlassModifier: ViewModifier {
    var radius: CGFloat = 24
    var glow: Bool = false
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial.opacity(0.85), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.22), Nova.cyan.opacity(glow ? 0.5 : 0.08), Nova.violet.opacity(glow ? 0.5 : 0.12)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1
                    )
            )
    }
}

extension View {
    func glass(_ radius: CGFloat = 24, glow: Bool = false) -> some View { modifier(GlassModifier(radius: radius, glow: glow)) }
}

/// Glass text field with a leading icon, used across auth and forms.
struct NovaField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var content: UITextContentType? = nil
    var capitalization: TextInputAutocapitalization = .never

    @State private var reveal = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(focused ? Nova.cyan : .white.opacity(0.85))
                .frame(width: 24)
            Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 24)
            Group {
                if secure && !reveal {
                    SecureField("", text: $text, prompt: Text(placeholder).foregroundStyle(.white.opacity(0.5)))
                } else {
                    TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(.white.opacity(0.5)))
                }
            }
            .focused($focused)
            .keyboardType(keyboard)
            .textContentType(content)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled()
            .foregroundStyle(.white)
            if secure {
                Button { reveal.toggle() } label: {
                    Image(systemName: reveal ? "eye.slash" : "eye").foregroundStyle(.white.opacity(0.7))
                }
                .accessibilityLabel(reveal ? "Masquer le mot de passe" : "Afficher le mot de passe")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Color.white.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(focused ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Color.white.opacity(0.12)), lineWidth: 1))
        .animation(.easeOut(duration: 0.2), value: focused)
    }
}

/// Glowing cyan→violet capsule button with built-in loading state.
struct GradientButton: View {
    let title: String
    var loading: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            ZStack {
                if loading {
                    ProgressView().tint(.white)
                } else {
                    Text(title).font(.system(size: 18, weight: .bold))
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Nova.gradient, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: Nova.cyan.opacity(0.45), radius: 14, x: -6, y: 4)
            .shadow(color: Nova.violet.opacity(0.45), radius: 14, x: 6, y: 4)
        }
        .buttonStyle(PressableStyle())
        .disabled(loading || !enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Inline error banner — shows the real server message.
struct ErrorBanner: View {
    let message: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Nova.danger)
            Text(message).font(.subheadline).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Nova.danger.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Nova.danger.opacity(0.4), lineWidth: 1))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

struct InfoBanner: View {
    let message: String
    var icon: String = "checkmark.seal.fill"
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Nova.cyan)
            Text(message).font(.subheadline).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Nova.cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Nova.cyan.opacity(0.35), lineWidth: 1))
    }
}

/// Avatar with optional gradient ring (stories).
struct Avatar: View {
    let url: URL?
    var name: String = ""
    var size: CGFloat = 44
    var ring: Bool = false

    var body: some View {
        ZStack {
            if ring {
                Circle().strokeBorder(Nova.ringGradient, lineWidth: 3)
            }
            RemoteImage(url: url) {
                ZStack {
                    LinearGradient(colors: [Nova.blue.opacity(0.6), Nova.violet.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(String(name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.4, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .clipShape(Circle())
            .padding(ring ? 5 : 0)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Remote image wrapper that fills its frame (thumbnails, avatars) or shows the whole picture.
/// Downsampling (1536 px max) + annulation hors écran via .task ; cache URLCache conservé.
/// (`.fit`, for posts, stories and messages) and shows a placeholder.
struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                } else if failed {
                    placeholder()
                } else if url != nil {
                    ZStack { Nova.surface; ProgressView().tint(Nova.secondary) }
                } else {
                    placeholder()
                }
            }
            .clipped()
            .task(id: url?.absoluteString ?? "") {
                image = nil
                failed = false
                guard let url else { return }
                do {
                    // URLSession.shared honore l'annulation du .task et utilise URLCache.shared
                    // (cache existant de NovaMeetApp.init : 64 Mo mémoire / 400 Mo disque).
                    var request = URLRequest(url: url)
                    // Wikimedia bloque certains chargements natifs sans Referer (HTTP 429).
                    // Envoyer le site officiel uniquement pour les images Wikimedia ; les médias privés
                    // Supabase et les autres hébergeurs conservent leur requête habituelle.
                    if let host = url.host?.lowercased(),
                       host == "thumb.wikimedia.org" || host == "upload.wikimedia.org" {
                        request.setValue(NovaLinks.website.absoluteString, forHTTPHeaderField: "Referer")
                    }
                    let (data, _) = try await URLSession.shared.data(for: request)
                    guard !Task.isCancelled else { return }
                    let decoded = await Task.detached(priority: .userInitiated) {
                        Self.downsampled(data: data)
                    }.value
                    guard !Task.isCancelled else { return }
                    if let decoded { image = decoded } else { failed = true }
                } catch is CancellationError {
                    // Vue hors écran ou URL remplacée : garder le placeholder, ne rien marquer en échec.
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
    }

    /// Réduit l'image à 1536 px max sur son plus grand côté avant décodage complet
    /// (1536 px suffit pour un post pleine largeur, même iPad ; les vignettes/avatars
    /// ne décompressent plus des originaux de plusieurs milliers de pixels).
    /// Repli sur l'image d'origine si la miniature échoue : jamais d'écran vide.
    private nonisolated static func downsampled(data: Data) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1536,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cg)
    }
}

extension RemoteImage where Placeholder == Color {
    init(url: URL?, contentMode: ContentMode = .fill) { self.init(url: url, contentMode: contentMode) { Nova.surface } }
}

struct VerifiedBadge: View {
    var size: CGFloat = 14
    var body: some View {
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: size))
            .foregroundStyle(Nova.cyan)
            .accessibilityLabel("Compte vérifié")
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Nova.gradient)
            Text(title).font(.headline).foregroundStyle(.white)
            Text(message).font(.subheadline).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}
