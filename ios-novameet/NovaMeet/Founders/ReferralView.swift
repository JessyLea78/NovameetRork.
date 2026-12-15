import SwiftUI
import UIKit

/// Referral (every signed-in user): personal code = @username, link, QR code,
/// real counters + history, manual code entry and direct sharing to other apps.
struct ReferralView: View {
    @Environment(AppSession.self) private var session
    @State private var stats: ReferralStatsData?
    @State private var manualCode = ""
    @State private var busy = false
    @State private var notice = ""
    @State private var noticeIsError = false
    @State private var showStories = false
    @State private var storyImage: UIImage?
    @State private var copied = false

    private var username: String { session.profile?.username ?? "" }
    private var link: String { NovaLinks.invite(username).absoluteString }
    private var qrImage: UIImage? { QRCodeMaker.image(for: link) }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.6)
            ScrollView {
                VStack(spacing: 20) {
                    header
                    myCodeCard
                    if !notice.isEmpty {
                        if noticeIsError { ErrorBanner(message: notice) } else { InfoBanner(message: notice) }
                    }
                    manualCard
                    shareCard
                    countersCard
                    historyCard
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Inviter des amis")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showStories) {
            ReferralStoriesSheet(username: username, link: link)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.badge.plus.fill").font(.system(size: 34)).foregroundStyle(Nova.gradient)
            Text("Invitez vos proches sur NovaMeet")
                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.center)
            Text("Partagez votre lien personnel. Les parrainages sont vérifiés avant validation.")
                .font(.subheadline).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
        }
    }

    private var myCodeCard: some View {
        VStack(spacing: 14) {
            Text("Votre code de parrainage").font(.headline).foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                Text("@\(username)").font(.system(size: 20, weight: .bold)).foregroundStyle(Nova.cyan)
                Spacer()
                Button { copy(link) } label: {
                    Label(copied ? "Copié !" : "Copier", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
            }
            Text(link).font(.callout).foregroundStyle(Nova.secondary).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let qrImage {
                Image(uiImage: qrImage).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 168, height: 168)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            HStack(spacing: 12) {
                ShareLink(item: link, subject: Text("Rejoins-moi sur NovaMeet")) {
                    Label("Partager mon lien", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity).frame(height: 48)
                }
                .buttonStyle(.borderedProminent).tint(Nova.violet)
                Button { showStories = true } label: {
                    Label("Créer une story", systemImage: "photo.on.rectangle.angled")
                        .frame(maxWidth: .infinity).frame(height: 48)
                }
                .buttonStyle(.bordered).tint(.white)
            }
        }
        .padding(18).glass(22)
    }

    private var manualCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("J’ai un code d’invitation").font(.headline).foregroundStyle(.white)
            Text("Saisissez le code (le @pseudo) de la personne qui vous a invité. Seuls les nouveaux comptes peuvent être parrainés.")
                .font(.subheadline).foregroundStyle(Nova.secondary)
            NovaField(icon: "key.fill", placeholder: "Code d’un ami, par ex. @amina", text: $manualCode)
            GradientButton(title: "Enregistrer ce parrainage", loading: busy,
                           enabled: !manualCode.trimmingCharacters(in: .whitespaces).isEmpty) {
                Task { await registerManual() }
            }
        }
        .padding(18).glass(22)
    }

    private var shareCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Partager via une autre application").font(.headline).foregroundStyle(.white)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                instagramButton
                DirectShareButton(label: "Snapchat", icon: "camera.fill",
                                  schemeURL: URL(string: "snapchat://add/\(username)"),
                                  fallbackText: shareText)
                DirectShareButton(label: "Facebook", icon: "f.square.fill",
                                  schemeURL: URL(string: "fb://facewebmodal/f?href=\(link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"),
                                  fallbackText: shareText)
                DirectShareButton(label: "Messenger", icon: "bubble.left.and.bubble.right.fill",
                                  schemeURL: URL(string: "fb-messenger://share?link=\(link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"),
                                  fallbackText: shareText)
                DirectShareButton(label: "TikTok", icon: "music.note",
                                  schemeURL: URL(string: "tiktok://"),
                                  fallbackText: shareText)
                DirectShareButton(label: "WhatsApp", icon: "message.fill",
                                  schemeURL: URL(string: "whatsapp://send?text=\(encoded(shareText))"),
                                  fallbackText: shareText)
                DirectShareButton(label: "Telegram", icon: "paperplane.fill",
                                  schemeURL: URL(string: "tg://msg?text=\(encoded(shareText))"),
                                  fallbackText: shareText)
                DirectShareButton(label: "X (Twitter)", icon: "xmark",
                                  schemeURL: URL(string: "https://x.com/intent/post?text=\(encoded(shareText))"),
                                  fallbackText: shareText)
                DirectShareButton(label: "SMS", icon: "envelope.fill",
                                  schemeURL: URL(string: "sms:&body=\(encoded(shareText))"),
                                  fallbackText: shareText)
                DirectShareButton(label: "iMessage", icon: "bubble.left.fill",
                                  schemeURL: URL(string: "sms:&body=\(encoded(shareText))"),
                                  fallbackText: shareText)
            }
            Text("Sans l’application installée, le partage iOS standard s’ouvre à la place. Aucune publication automatique.")
                .font(.caption).foregroundStyle(Nova.secondary)
        }
        .padding(18).glass(22)
    }

    private var instagramButton: some View {
        Group {
            if let url = URL(string: "instagram-stories://share"), UIApplication.shared.canOpenURL(url) {
                Button { shareToInstagramStory() } label: { shareLabel("Instagram (Story)", "camera") }
                .buttonStyle(PressableStyle())
            } else {
                let img = Image(uiImage: storyImageForShare())
                ShareLink(item: img, subject: Text("Mon invitation NovaMeet"), message: Text(shareText), preview: SharePreview("Mon invitation NovaMeet", image: img)) {
                    shareLabel("Instagram (Story)", "camera")
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private func shareLabel(_ label: String, _ icon: String) -> some View {
        Label(label, systemImage: icon)
            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }

    private var countersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Vos parrainages").font(.headline).foregroundStyle(.white)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                counter("Total", stats?.total ?? 0)
                counter("En attente", stats?.pending ?? 0)
                counter("Validés", stats?.validated ?? 0)
                counter("Refusés", stats?.rejected ?? 0)
            }
        }
        .padding(18).glass(22)
    }

    private func counter(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 4) {
            Text("\(value)").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
            Text(label).font(.caption).foregroundStyle(Nova.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var historyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Historique").font(.headline).foregroundStyle(.white)
            if let stats, !stats.history.isEmpty {
                ForEach(stats.history) { item in
                    HStack(spacing: 12) {
                        Avatar(url: item.avatar_url.flatMap(URL.init(string:)), name: item.display_name ?? item.username ?? "?", size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("@\(item.username ?? "compte supprimé")").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(item.display_name ?? "").font(.caption).foregroundStyle(Nova.secondary)
                        }
                        Spacer()
                        Text(statusLabel(item.status))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(statusColor(item.status))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(statusColor(item.status).opacity(0.15), in: Capsule())
                    }
                }
            } else {
                Text("Aucun parrainage pour le moment. Partagez votre lien pour inviter vos proches !")
                    .font(.subheadline).foregroundStyle(Nova.secondary)
            }
        }
        .padding(18).glass(22)
    }

    // MARK: Actions

    private var shareText: String { "Rejoins-moi sur NovaMeet avec mon lien d’invitation : \(link)" }
    private func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }

    private func statusLabel(_ status: String?) -> String {
        switch status {
        case "validated": return "Validé"
        case "rejected": return "Refusé"
        default: return "En attente"
        }
    }
    private func statusColor(_ status: String?) -> Color {
        switch status {
        case "validated": return Nova.mint
        case "rejected": return Nova.danger
        default: return Nova.amber
        }
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        copied = true
        Haptics.tap()
        Task { try? await Task.sleep(for: .seconds(2)); copied = false }
    }

    private func storyImageForShare() -> UIImage {
        if let storyImage { return storyImage }
        let artwork = StoryArtwork(model: .luxe, username: username, link: link,
                                   hook: "Rejoins-moi sur NovaMeet !", accent: Nova.founderGold,
                                   qr: qrImage, width: 1080)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 1
        let img = renderer.uiImage ?? UIImage()
        storyImage = img
        return img
    }

    private func shareToInstagramStory() {
        let img = storyImageForShare()
        shareStoryToInstagram(img) { url in
            UIApplication.shared.open(url)
        }
    }

    private func registerManual() async {
        let code = manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "@", with: "").lowercased()
        guard !code.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let outcome = try await FoundersAPI.registerReferral(username: code)
            let msg = FoundersAPI.referralMessage(ok: outcome.ok, reason: outcome.reason)
            notice = msg.text
            noticeIsError = msg.isError
            if outcome.ok {
                manualCode = ""
                Haptics.success()
                await load()
            } else {
                Haptics.error()
            }
        } catch {
            notice = friendlyMessage(error)
            noticeIsError = true
            Haptics.error()
        }
    }

    private func load() async {
        stats = try? await FoundersAPI.referralStats()
    }
}

/// Button that opens another app directly when it is installed (`canOpenURL`),
/// otherwise falls back to the standard iOS share sheet (`ShareLink`).
private struct DirectShareButton: View {
    let label: String
    let icon: String
    let schemeURL: URL?
    let fallbackText: String

    private var canOpen: Bool {
        guard let schemeURL else { return false }
        if schemeURL.scheme == "https" { return true }
        return UIApplication.shared.canOpenURL(schemeURL)
    }

    var body: some View {
        Group {
            if canOpen, let schemeURL {
                Button { UIApplication.shared.open(schemeURL) } label: { labelView }
                .buttonStyle(PressableStyle())
            } else {
                ShareLink(item: fallbackText, subject: Text("Mon invitation NovaMeet")) { labelView }
                .buttonStyle(PressableStyle())
            }
        }
        .accessibilityLabel(label)
    }

    private var labelView: some View {
        Label(label, systemImage: icon)
            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}
