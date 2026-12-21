import SwiftUI
import UIKit

/// Tableau de parrainage d'un fondateur (option A : aucun traçage de clics).
///
/// Cinq compteurs **réels**, calculés par le serveur (`founder_referral_board`) :
/// comptes attribués à son lien, inscriptions confirmées (e-mail confirmé, ou connexion
/// Apple/Google réellement effectuée), en attente,
/// validés, refusés. Le lien personnel est son identifiant : `novameet://r/<identifiant>`.
struct FounderReferralBoardView: View {
    @Environment(AppSession.self) private var session
    @State private var board: FoundersAPI.ReferralBoard?
    @State private var error: String?
    @State private var loading = true
    @State private var copied = false
    @State private var applied: String?

    private var username: String { board?.code.isEmpty == false ? (board?.code ?? "") : (session.profile?.username ?? "") }
    private var link: String { NovaLinks.referral(username).absoluteString }
    private var shareText: String {
        "Rejoignez-moi sur NovaMeet : \(link)\nCode de parrainage : @\(username)"
    }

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
                    linkCard
                    countersCard
                    explanation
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
            }
            Text("Code à saisir si le lien ne s'ouvre pas : @\(username)")
                .font(.caption).foregroundStyle(.white.opacity(0.6))
        }
        .padding(16)
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
    }

    private var countersCard: some View {
        VStack(spacing: 0) {
            statRow("Personnes attribuées à votre lien", board?.attributed, icon: "person.2.fill", highlight: true)
            divider
            statRow("Inscriptions confirmées (e-mail, Apple ou Google)", board?.confirmed, icon: "checkmark.seal.fill", highlight: true)
            divider
            statRow("Parrainages en attente", board?.pending, icon: "clock.fill")
            divider
            statRow("Parrainages validés", board?.validated, icon: "checkmark.seal.fill")
            divider
            statRow("Parrainages refusés", board?.rejected, icon: "xmark.seal.fill")
        }
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
    }

    private var divider: some View {
        Rectangle().fill(Nova.founderGold.opacity(0.12)).frame(height: 1).padding(.leading, 52)
    }

    private func statRow(_ title: String, _ value: Int?, icon: String, highlight: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(highlight ? Nova.founderGold : .white.opacity(0.6))
                .frame(width: 26)
            Text(title)
                .font(.subheadline).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value.map(String.init) ?? "—")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(highlight ? Nova.founderGold : .white)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Comment sont comptés ces chiffres").font(.subheadline.weight(.bold)).foregroundStyle(.white)
            Text("« Attribuées » compte les comptes inscrits avec votre lien. « Confirmées » ne retient que ceux dont l'e-mail est vérifié. « En attente » et « validés » suivent la vérification faite par NovaMeet. Aucun chiffre n'est estimé, et aucun clic n'est suivi.")
                .font(.footnote).foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            if let applied {
                Text(applied).font(.footnote).foregroundStyle(Nova.founderGold)
            }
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

    private var totals: (attributed: Int, confirmed: Int, pending: Int, validated: Int, rejected: Int) {
        (rows.reduce(0) { $0 + $1.attributed }, rows.reduce(0) { $0 + $1.confirmed },
         rows.reduce(0) { $0 + $1.pending }, rows.reduce(0) { $0 + $1.validated },
         rows.reduce(0) { $0 + $1.rejected })
    }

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
            Text("Vue globale OWNER").font(.caption.weight(.semibold)).tracking(2)
                .foregroundStyle(Nova.founderGold)
            Text("\(rows.count) fondateur\(rows.count > 1 ? "s" : "")")
                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
            HStack(spacing: 14) {
                mini("Attribués", totals.attributed)
                mini("Confirmés", totals.confirmed)
                mini("En attente", totals.pending)
                mini("Validés", totals.validated)
                mini("Refusés", totals.rejected)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private func mini(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(Nova.founderGold)
            Text(label).font(.caption2).foregroundStyle(.white.opacity(0.6))
        }
    }

    private func founderCard(_ row: FoundersAPI.OwnerReferralRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("n° \(row.founder_number)")
                    .font(.caption.weight(.bold)).foregroundStyle(Nova.founderBg)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Nova.founderGold, in: Capsule())
                Text(row.display_name ?? "@\(row.username ?? "—")")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Spacer()
                if let username = row.username {
                    Text("@\(username)").font(.caption).foregroundStyle(.white.opacity(0.55))
                }
            }
            HStack(spacing: 14) {
                mini("Attribués", row.attributed)
                mini("Confirmés", row.confirmed)
                mini("En attente", row.pending)
                mini("Validés", row.validated)
                mini("Refusés", row.rejected)
            }
        }
        .padding(14)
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
