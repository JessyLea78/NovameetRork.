import SwiftUI
import UIKit
import Photos
import CoreImage
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

// MARK: - QR code (on-device, CoreImage)

enum QRCodeMaker {
    static func image(for text: String, size: CGFloat = 480) -> UIImage? {
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = size / max(output.extent.width, 1)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Native iOS share sheet for generated image assets. `Image` itself is not a
/// Transferable item on the deployment SDK, so share the original UIImage.
@MainActor
struct NativeShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = controller.view
            popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Story models (1080 × 1920 when rendered)

enum StoryModel: String, CaseIterable, Identifiable {
    case luxe = "Luxe élégant"
    case streetwear = "Streetwear"
    case pastel = "Aesthetic pastel"
    case gaming = "Gaming futuriste"
    case international = "Social international"
    var id: String { rawValue }

    var baseAccent: Color {
        switch self {
        case .luxe: return Nova.founderGold
        case .streetwear: return Nova.amber
        case .pastel: return Nova.pink
        case .gaming: return Nova.cyan
        case .international: return Nova.blue
        }
    }
    var background: Color {
        switch self {
        case .luxe: return Nova.founderBg
        case .streetwear: return Color(red: 0.05, green: 0.05, blue: 0.07)
        case .pastel: return Color(red: 0.98, green: 0.93, blue: 0.96)
        case .gaming: return Color(red: 0.03, green: 0.02, blue: 0.10)
        case .international: return Nova.bg
        }
    }
    var isLight: Bool { self == .pastel }
}

/// One story artwork. All metrics scale from `width` (360 pt preview → 1080 pt render).
struct StoryArtwork: View {
    let model: StoryModel
    let username: String
    let link: String
    let hook: String
    let accent: Color
    let qr: UIImage?
    let width: CGFloat

    private var u: CGFloat { width / 360 }

    var body: some View {
        ZStack {
            model.background.ignoresSafeArea()
            decorations
            VStack(spacing: 18 * u) {
                Spacer()
                Image("brand_mark")
                    .resizable().scaledToFit()
                    .frame(width: 150 * u, height: 150 * u)
                Text("MEET BEYOND BORDERS")
                    .font(.system(size: 13 * u, weight: .bold))
                    .tracking(2.5 * u)
                    .foregroundStyle(accent)
                if !hook.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(hook)
                        .font(.system(size: model == .streetwear ? 30 * u : 24 * u, weight: .heavy))
                        .foregroundStyle(model.isLight ? Color(red: 0.16, green: 0.12, blue: 0.24) : .white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24 * u)
                }
                Text("@\(username)")
                    .font(.system(size: 34 * u, weight: .heavy))
                    .foregroundStyle(model.isLight ? Color(red: 0.16, green: 0.12, blue: 0.24) : .white)
                if let qr {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable().scaledToFit()
                        .frame(width: 150 * u, height: 150 * u)
                        .padding(10 * u)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16 * u, style: .continuous))
                }
                VStack(spacing: 4 * u) {
                    Text(link)
                        .font(.system(size: 15 * u, weight: .semibold))
                        .foregroundStyle(model.isLight ? Color(red: 0.16, green: 0.12, blue: 0.24) : .white)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("Code : @\(username)")
                        .font(.system(size: 16 * u, weight: .bold))
                        .foregroundStyle(Nova.founderBg)
                        .padding(.horizontal, 14 * u).padding(.vertical, 6 * u)
                        .background(accent, in: Capsule())
                }
                Spacer()
                Text("Rejoignez-moi sur NovaMeet")
                    .font(.system(size: 12 * u, weight: .medium))
                    .foregroundStyle((model.isLight ? Color.black : .white).opacity(0.6))
                    .padding(.bottom, 20 * u)
            }
            .frame(width: width, height: width * 16 / 9)
        }
        .frame(width: width, height: width * 16 / 9)
        .clipped()
    }

    @ViewBuilder private var decorations: some View {
        switch model {
        case .luxe:
            VStack {
                Rectangle().fill(accent.opacity(0.5)).frame(height: 1)
                Spacer()
                Rectangle().fill(accent.opacity(0.5)).frame(height: 1)
            }.padding(14 * u)
        case .streetwear:
            VStack(spacing: 10 * u) {
                ForEach(0..<3, id: \.self) { i in
                    Rectangle().fill(accent.opacity(i == 1 ? 0.9 : 0.35))
                        .frame(height: (i == 1 ? 8 : 3) * u)
                        .rotationEffect(.degrees(-4))
                        .offset(y: CGFloat(i) * -20 * u)
                }
                Spacer()
            }.padding(.top, 26 * u)
        case .pastel:
            Circle().fill(accent.opacity(0.22)).frame(width: 300 * u, height: 300 * u)
                .offset(x: 120 * u, y: -260 * u)
            Circle().fill(Nova.blue.opacity(0.18)).frame(width: 220 * u, height: 220 * u)
                .offset(x: -130 * u, y: 260 * u)
        case .gaming:
            VStack(spacing: 18 * u) {
                ForEach(0..<10, id: \.self) { _ in
                    Rectangle().fill(accent.opacity(0.10)).frame(height: 1)
                }
            }
            .frame(width: width)
        case .international:
            VStack {
                Spacer()
                HStack(spacing: 10 * u) {
                    ForEach(["🌍", "🤝", "💬", "✈️", "🌐"], id: \.self) { Text($0).font(.system(size: 22 * u)) }
                }
                .padding(.bottom, 60 * u)
            }
        }
    }
}

// MARK: - Story creation sheet

struct ReferralStoriesSheet: View {
    let username: String
    let link: String

    @Environment(\.dismiss) private var dismiss
    @State private var model: StoryModel = .luxe
    @State private var hook = "Rejoins-moi sur NovaMeet !"
    @State private var accentChoice: Color?
    @State private var rendered: UIImage?
    @State private var isSharingImage = false
    @State private var busy = false
    @State private var savedMessage = ""

    private var qrImage: UIImage? { QRCodeMaker.image(for: link) }
    private var accent: Color { accentChoice ?? model.baseAccent }
    private let accents: [Color] = [Nova.cyan, Nova.blue, Nova.violet, Nova.pink, Nova.amber, Nova.founderGold, Nova.mint]

    var body: some View {
        NavigationStack {
            ZStack {
                NovaBackground(intensity: 0.5)
                ScrollView {
                    VStack(spacing: 18) {
                        Picker("Modèle", selection: $model) {
                            ForEach(StoryModel.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.menu)

                        StoryArtwork(model: model, username: username, link: link, hook: hook, accent: accent, qr: qrImage, width: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1))

                        NovaField(icon: "textformat", placeholder: "Votre texte d’accroche (optionnel)", text: $hook)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Couleur d’accent").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            HStack(spacing: 10) {
                                ForEach(Array(accents.enumerated()), id: \.offset) { _, c in
                                    Button { accentChoice = c } label: {
                                        Circle().fill(c).frame(width: 34, height: 34)
                                            .overlay(Circle().strokeBorder(accent == c ? Color.white : .clear, lineWidth: 2))
                                    }
                                    .accessibilityLabel("Couleur d’accent")
                                }
                                Button { accentChoice = nil } label: {
                                    Text("Modèle").font(.caption.weight(.bold)).foregroundStyle(.white)
                                        .padding(.horizontal, 10).frame(height: 34)
                                        .background(Color.white.opacity(0.12), in: Capsule())
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if !savedMessage.isEmpty { InfoBanner(message: savedMessage) }

                        GradientButton(title: rendered == nil ? "Générer l’image (1080 × 1920)" : "Régénérer l’image", loading: busy) {
                            render()
                        }
                        if let rendered {
                            HStack(spacing: 12) {
                                Button { saveToPhotos(rendered) } label: {
                                    Label("Enregistrer dans Photos", systemImage: "photo.on.rectangle.angled")
                                        .frame(maxWidth: .infinity).frame(height: 50)
                                }
                                .buttonStyle(.borderedProminent).tint(Nova.blue)
                                Button { isSharingImage = true } label: {
                                    Label("Partager", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity).frame(height: 50)
                                }
                                .buttonStyle(.bordered).tint(.white)
                            }
                        }
                        Text("Aucune publication automatique : vous choisissez où partager votre image.")
                            .font(.caption).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
                    }
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Stories d’invitation")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }.foregroundStyle(.white)
                }
            }
            .sheet(isPresented: $isSharingImage) {
                if let rendered {
                    NativeShareSheet(activityItems: [rendered, "Rejoins-moi sur NovaMeet : \(link)"])
                }
            }
        }
    }

    private func render() {
        busy = true
        savedMessage = ""
        let artwork = StoryArtwork(model: model, username: username, link: link, hook: hook, accent: accent, qr: qrImage, width: 1080)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 1
        rendered = renderer.uiImage
        busy = false
        Haptics.success()
    }

    private func saveToPhotos(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    savedMessage = "Accès à la photothèque refusé. Vous pouvez partager l’image directement."
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: image.pngData() ?? Data(), options: nil)
                }) { ok, _ in
                    DispatchQueue.main.async {
                        savedMessage = ok ? "Image enregistrée dans Photos." : "L’enregistrement a échoué. Réessayez ou partagez l’image."
                        if ok { Haptics.success() }
                    }
                }
            }
        }
    }
}

/// Copies the story image as an Instagram story sticker (when Instagram is installed).
func shareStoryToInstagram(_ image: UIImage, open: @escaping (URL) -> Void) {
    if let data = image.pngData() {
        UIPasteboard.general.setValue(data, forPasteboardType: "com.instagram.sharedSticker")
    }
    if let url = URL(string: "instagram-stories://share") {
        open(url)
    }
}
