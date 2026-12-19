import SwiftUI

/// OWNER admin hub. Every screen below calls OWNER-only RPCs (2FA never required, migration 45)
/// (see AdminAPI.swift / migration 23); refusals show the 2FA banner.
struct OwnerAdminView: View {

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Nova.gradient)
                        Image(systemName: "crown.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Centre OWNER")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("Comptes, fondateurs, certifications, modération et sécurité du compte propriétaire. Chaque action est vérifiée côté serveur (2FA requise).")
                            .font(.footnote)
                            .foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("NovaMeet")
            }
            .adminRow()

            Section("Gestion") {
                row(icon: "chart.bar.fill", tint: Nova.cyan, title: "Vue d'ensemble", subtitle: "Utilisateurs, publications, fondateurs, signalements") {
                    AdminOverviewView()
                }
                row(icon: "person.2.fill", tint: Nova.blue, title: "Utilisateurs", subtitle: "Recherche, détail, suspension et levée") {
                    AdminUsersView()
                }
                row(icon: "star.circle.fill", tint: Nova.violet, title: "Fondateurs", subtitle: "N°001 OWNER, attribution du numéro suivant") {
                    AdminFoundersView()
                }
                row(icon: "envelope.open.fill", tint: Nova.pink, title: "Invitations fondateurs", subtitle: "Créer un lien, QR code, révoquer une invitation") {
                    AdminInvitationsView()
                }
            }

            Section("Contenus et modération") {
                row(icon: "person.3.fill", tint: Nova.cyan, title: "Profils officiels", subtitle: "Les 13 identités et leurs statistiques réelles") {
                    AdminEditorialProfilesView()
                }
                row(icon: "calendar", tint: Nova.blue, title: "Calendrier", subtitle: "Publications programmées par jour") {
                    AdminCalendarView()
                }
                row(icon: "flag.fill", tint: Nova.pink, title: "Signalements", subtitle: "Derniers signalements des utilisateurs") {
                    AdminReportsView()
                }
                row(icon: "checkmark.seal.fill", tint: Nova.blue, title: "Certifications", subtitle: "Demandes (réception désactivée pour l’instant)") {
                    AdminCertificationsView()
                }
            }

            Section("Sécurité") {
                row(icon: "iphone.and.arrow.forward", tint: Nova.mint, title: "Sessions actives", subtitle: "Appareils connectés au compte OWNER") {
                    AdminSessionsView()
                }
                row(icon: "clock.arrow.circlepath", tint: Nova.secondary, title: "Historique", subtitle: "Connexions et actions de sécurité") {
                    AdminAuditView()
                }
            }

            Section("Système") {
                row(icon: "switch.2", tint: Nova.violet, title: "Fonctionnalités", subtitle: "Activer ou désactiver les modules") {
                    AdminFlagsView()
                }
            }
        }
        .adminListStyle()
        .navigationTitle("Centre OWNER")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
    }

    private func row<D: View>(icon: String, tint: Color, title: String, subtitle: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink { destination() } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(0.16))
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(subtitle).font(.caption).foregroundStyle(Nova.secondary).lineLimit(2)
                }
                Spacer()
            }
            .padding(.vertical, 4)
        }
        .adminRow()
    }
}
