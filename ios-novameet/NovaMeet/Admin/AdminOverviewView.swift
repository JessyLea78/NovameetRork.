import SwiftUI

/// Screen 1 — real OWNER counts (`owner_overview`, migration 23).
struct AdminOverviewView: View {
    @State private var overview: OwnerOverview?
    @State private var loading = true
    @State private var error: Error?

    var body: some View {
        List {
            if let error {
                Section { AdminErrorSection(error: error) { Task { await load() } } }
                    .adminRow()
            } else if loading && overview == nil {
                Section {
                    HStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Chargement des chiffres…").foregroundStyle(Nova.secondary)
                    }
                }
                .adminRow()
            } else if let overview {
                Section {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        AdminStatTile(title: "Utilisateurs", value: compactCount(overview.total_users), icon: "person.2.fill", tint: Nova.cyan)
                        AdminStatTile(title: "Nouveaux (24 h)", value: compactCount(overview.new_24h), icon: "person.badge.plus.fill", tint: Nova.mint)
                        AdminStatTile(title: "Nouveaux (7 jours)", value: compactCount(overview.new_7d), icon: "calendar", tint: Nova.blue)
                        AdminStatTile(title: "Publications", value: compactCount(overview.posts), icon: "photo.stack", tint: Nova.violet)
                        AdminStatTile(
                            title: "Fondateurs", value: "\(overview.founders)/100", icon: "star.circle.fill", tint: Nova.cyan,
                            detail: "\(overview.places_left) place(s) restante(s)")
                        AdminStatTile(title: "Signalements", value: compactCount(overview.reports), icon: "flag.fill", tint: Nova.danger)
                        AdminStatTile(title: "Comptes suspendus", value: compactCount(overview.suspended), icon: "hand.raised.fill", tint: Nova.amber)
                        AdminStatTile(title: "Certifications en attente", value: compactCount(overview.pending_certifications), icon: "checkmark.seal.fill", tint: Nova.pink)
                        AdminStatTile(title: "Publications programmées", value: compactCount(overview.scheduled_posts), icon: "calendar.badge.clock", tint: Nova.blue)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    Text("Vue d'ensemble")
                } footer: {
                    Text("Chiffres réels renvoyés par le serveur. Tirez vers le bas pour actualiser.")
                }
            }
        }
        .adminListStyle()
        .navigationTitle("Vue d'ensemble")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        if overview == nil { loading = true }
        error = nil
        do {
            overview = try await AdminAPI.overview()
        } catch {
            self.error = error
            if AdminAPI.isMFAError(error) { overview = nil }
        }
        loading = false
    }
}
