import SwiftUI
import UIKit

/// Tableau de parrainage d'un fondateur : lien et QR personnels, compteur calculé côté serveur.
/// Les lignes de referral correspondent à des comptes réellement créés, jamais à des clics.
/// Le lien personnel utilise `/r/<identifiant>`, distinct de l'invitation fondateur `/i/<code>`.
struct FounderReferralBoardView: View {
    @State private var board: FoundersAPI.ReferralBoard?
    @State private var error: String?
    @State private var loading = true
    @State private var copied = false
    @State private var isSharingQR = false

    private var username: String { board?.code ?? "" }
    private var link: String { username.isEmpty ? "" : NovaLinks.referral(username).absoluteString }
    private var qrImage: UIImage? { username.isEmpty ? nil : QRCodeMaker.image(for: link) }
    private var shareText: String { "Rejoignez-moi sur NovaMeet via mon lien personnel : \(link)" }

    var body: some View {
        ZStack {
            Nova.founderBg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    header
                    if let error {
                        ErrorBanner(message: error)
                        Button("Réessayer") { Task { await load() } }
                            .font(.subheadline.weight(.bold)).foregroundStyle(Nova.founderGold)
                    }
                    if let board, !board.code.isEmpty {
                        linkCard
                        countersCard
                        explanation
                    }
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            if loading && board == nil { ProgressView().tint(Nova.founderGold) }
        }
        .navigationTitle("Mon parrainage")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
        .refreshable { await load() }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.2.badge.plus.fill")
                .font(.system(size: 32)).foregroundStyle(Nova.founderGold)
            Text("Votre tableau de parrainage")
                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("Chaque personne inscrite avec votre lien vous est attribuée. Les chiffres viennent uniquement des comptes et parrainages réellement enregistrés.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
        }
        .padding(.top, 6)
    }

    private var linkCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Votre lien personnel").font(.caption.weight(.semibold))
                .foregroundStyle(Nova.founderGold).textCase(.uppercase)
            Text(link)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.7)
            if let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none).resizable().scaledToFit()
                    .frame(width: 192, height: 192)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("QR code de votre lien de parrainage personnel")
            }
            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = link
                    Haptics.success()
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(2)); copied = false }
                } label: {
                    Label(copied ? "Lien copié" : "Copier le lien", systemImage: copied ? "checkmark" : "doc.on.doc.fill")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Nova.founderBg)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(Nova.founderGold, in: Capsule())
                }
                .buttonStyle(PressableStyle())

                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(Nova.founderGold)
                        .frame(width: 46, height: 46)
                        .background(Nova.founderCard, in: Circle())
                        .overlay(Circle().strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
                }
                if let qrImage {
                    Button { isSharingQR = true } label: {
                        Image(systemName: "qrcode")
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(Nova.founderGold)
                            .frame(width: 46, height: 46)
                            .background(Nova.founderCard, in: Circle())
                            .overlay(Circle().strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Partager le QR code de parrainage")
                }
            }
        }
        .padding(16)
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
        .sheet(isPresented: $isSharingQR) {
            if let qrImage {
                NativeShareSheet(activityItems: [qrImage, "Mon QR de parrainage NovaMeet : \(link)"])
            }
        }
    }

    private var countersCard: some View {
        VStack(spacing: 8) {
            Text("\(board?.attributed ?? 0)")
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .foregroundStyle(Nova.founderGold)
            Text("personnes parrainées")
                .font(.headline).foregroundStyle(.white)
            Text("Chaque compte ne peut être attribué qu’une seule fois. Les clics, scans et téléchargements ne sont pas comptés.")
                .font(.footnote).foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Attribution sécurisée").font(.subheadline.weight(.bold)).foregroundStyle(.white)
            Text("Le serveur attribue un compte uniquement à la création d’un nouvel utilisateur, si le lien a été ouvert avant cette création. Un compte existant ne peut pas réclamer ce parrainage après coup.")
                .font(.footnote).foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Nova.founderCard.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func load() async {
        loading = true
        error = nil
        do { board = try await FoundersAPI.referralBoard() }
        catch { self.error = friendlyMessage(error) }
        loading = false
    }
}

/// Vue globale du OWNER : chaque fondateur et ses résultats de parrainage.
struct OwnerReferralOverviewView: View {
    @State private var rows: [FoundersAPI.OwnerReferralRow] = []
    @State private var error: String?
    @State private var loading = true

    private var totalReferred: Int { rows.reduce(0) { $0 + $1.attributed } }

    var body: some View {
        ZStack {
            Nova.founderBg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    summary
                    if let error {
                        ErrorBanner(message: error)
                        Button("Réessayer") { Task { await load() } }
                            .font(.subheadline.weight(.bold)).foregroundStyle(Nova.founderGold)
                    }
                    if rows.isEmpty && !loading {
                        Text("Aucun fondateur enregistré pour le moment.")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.6)).padding(20)
                    }
                    ForEach(rows) { row in founderCard(row) }
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            if loading && rows.isEmpty { ProgressView().tint(Nova.founderGold) }
        }
        .navigationTitle("Parrainages des fondateurs")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
        .refreshable { await load() }
    }

    private var summary: some View {
        VStack(spacing: 6) {
            Text("TABLEAU GLOBAL OWNER").font(.caption.weight(.semibold)).tracking(2)
                .foregroundStyle(Nova.founderGold)
            Text("\(rows.count) fondateur\(rows.count > 1 ? "s" : "")")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
            Text("TOTAL · \(totalReferred)")
                .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(Nova.founderGold)
            Text("personnes parrainées")
                .font(.subheadline).foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
    }

    private func founderCard(_ row: FoundersAPI.OwnerReferralRow) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "Fondateur %03d", row.founder_number))
                    .font(.subheadline.weight(.bold)).foregroundStyle(Nova.founderGold)
                Text("@\(row.username ?? "—")")
                    .font(.subheadline).foregroundStyle(.white)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(row.attributed)")
                    .font(.system(size: 25, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("parrainés").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(16)
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Nova.founderGold.opacity(0.3), lineWidth: 1))
    }

    private func load() async {
        loading = true
        error = nil
        do { rows = try await FoundersAPI.ownerReferralOverview() }
        catch { self.error = friendlyMessage(error) }
        loading = false
    }
}
