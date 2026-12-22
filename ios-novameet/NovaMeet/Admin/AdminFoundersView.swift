import SwiftUI
import Supabase

/// Screen 3 — founders (`owner_founders`): real counter x/100, n°001 OWNER,
/// and direct assignment of the next number (`assign_personal_founder`)
/// after searching existing members by name, username, or UUID.
struct AdminFoundersView: View {
    @Environment(ToastCenter.self) private var toast
    @State private var founders: [AdminFounder] = []
    @State private var loading = true
    @State private var error: Error?

    @State private var search = ""
    @State private var results: [AdminUser] = []
    @State private var searching = false
    @State private var searched = false
    @State private var assigningId: UUID?
    @State private var pendingAssign: AdminUser?

    /// UI preview only; the server recomputes under its transaction lock and
    /// returns the number actually assigned, so stale screens cannot misreport it.
    private var nextAvailableFounderNumber: Int? {
        let occupied = Set(founders.compactMap(\.founder_number))
        return (2...100).first { !occupied.contains($0) }
    }

    var body: some View {
        List {
            if let error {
                Section { AdminErrorSection(error: error) { Task { await load() } } }
                    .adminRow()
            } else if loading && founders.isEmpty {
                Section {
                    HStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Chargement des fondateurs…").foregroundStyle(Nova.secondary)
                    }
                }
                .adminRow()
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Fondateurs attribués")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Spacer()
                            Text("\(founders.count)/100")
                                .font(.headline).foregroundStyle(Nova.cyan)
                        }
                        ProgressView(value: Double(min(founders.count, 100)), total: 100)
                            .tint(Nova.cyan)
                        Text("N°001 est réservé au compte OWNER. Le serveur attribue le plus petit numéro libre de 002 à 100, dans la limite de 100 fondateurs au total.")
                            .font(.footnote).foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }
                .adminRow()

                if founders.isEmpty {
                    Section {
                        EmptyState(icon: "star.slash", title: "Aucun fondateur",
                                   message: "Le serveur ne renvoie encore aucun fondateur. Le n°001 OWNER apparaîtra ici dès qu'il est enregistré.")
                    }
                    .adminRow()
                } else {
                    Section("Liste (par numéro)") {
                        ForEach(founders) { founder in
                            HStack(spacing: 12) {
                                Text(founder.founder_number.map { String(format: "N°%03d", $0) } ?? "—")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(founder.founder_number == 1 ? Nova.amber : Nova.cyan)
                                    .frame(width: 52, alignment: .leading)
                                Avatar(url: founder.avatarURL, name: founder.username ?? "?", size: 42)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(founder.display_name?.isEmpty == false ? founder.display_name! : (founder.username ?? "Utilisateur"))
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text("@\(founder.username ?? "—") · \(founder.role == "owner" ? "OWNER" : "Fondateur")")
                                        .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                                    if let granted = founder.granted_at {
                                        Text("Depuis le \(AdminDates.day(granted))")
                                            .font(.caption2).foregroundStyle(Nova.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                                if founder.founder_number == 1 {
                                    Image(systemName: "crown.fill").foregroundStyle(Nova.amber)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .adminRow()
                    }
                }

                Section {
                    NovaField(icon: "magnifyingglass", placeholder: "Nom, nom d’utilisateur ou identifiant", text: $search)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    Button {
                        Task { await searchUsers() }
                    } label: {
                        HStack {
                            Text("Rechercher").foregroundStyle(Nova.cyan)
                            Spacer()
                            if searching { ProgressView().tint(.white) }
                        }
                    }
                    .disabled(searching || search.trimmingCharacters(in: .whitespaces).isEmpty)
                    .adminRow()

                    if searched && results.isEmpty && !searching {
                        Text("Aucun membre trouvé pour « \(search) ». Essayez un nom, un nom d’utilisateur ou un identifiant.")
                            .font(.footnote).foregroundStyle(Nova.secondary)
                            .adminRow()
                    }
                    ForEach(results) { candidate in
                        HStack(spacing: 12) {
                            Avatar(url: candidate.avatarURL, name: candidate.username, size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.display_name?.isEmpty == false ? candidate.display_name! : candidate.username)
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                Text("@\(candidate.username) · \(candidate.roleText)")
                                    .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            if candidate.founder_number != nil || candidate.app_role != nil {
                                AdminStatusChip(text: "Déjà fondateur", tint: Nova.secondary)
                            } else {
                                Button {
                                    pendingAssign = candidate
                                } label: {
                                    Text(assigningId == candidate.id ? "Attribution…" :
                                         nextAvailableFounderNumber.map { String(format: "Attribuer N°%03d", $0) } ?? "Plafond atteint")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Nova.gradient, in: Capsule())
                                }
                                .disabled(assigningId != nil || nextAvailableFounderNumber == nil)
                            }
                        }
                        .padding(.vertical, 4)
                        .adminRow()
                    }
                } header: {
                    Text("Attribuer un numéro de fondateur")
                } footer: {
                    Text("Attribue immédiatement le prochain numéro libre à un membre existant. Cette action est définitive côté serveur.")
                }
            }
        }
        .adminListStyle()
        .navigationTitle("Fondateurs")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .refreshable { await load() }
        .task { await load() }
        .task { await listenForFounderUpdates() }
        .alert("Attribuer un numéro de fondateur ?", isPresented: Binding(
            get: { pendingAssign != nil },
            set: { if !$0 { pendingAssign = nil } }
        )) {
            Button("Annuler", role: .cancel) { pendingAssign = nil }
            Button("Confirmer l’attribution") {
                if let candidate = pendingAssign {
                    pendingAssign = nil
                    Task { await assign(candidate) }
                }
            }
            .disabled(nextAvailableFounderNumber == nil)
        } message: {
            if let candidate = pendingAssign, let number = nextAvailableFounderNumber {
                let numberLabel = String(format: "%03d", number)
                Text("@\(candidate.username) recevra le N°\(numberLabel). Le serveur vérifiera et renverra le numéro réellement attribué.")
            } else if let candidate = pendingAssign {
                Text("Aucun numéro fondateur n’est disponible pour @\(candidate.username).")
            }
        }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            founders = try await AdminAPI.founders()
        } catch {
            self.error = error
            if AdminAPI.isMFAError(error) { founders = [] }
        }
        loading = false
    }

    private func listenForFounderUpdates() async {
        guard let uid = Supa.base.auth.currentUser?.id else { return }
        let channel = Supa.base.channel("owner-founders-\(UUID().uuidString.prefix(8))")
        let inserts = channel.postgresChange(InsertAction.self, schema: "public", table: "notifications",
            filter: "user_id=eq.\(uid.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch { return }
        for await _ in inserts { await load() }
        await channel.unsubscribe()
    }

    private func searchUsers() async {
        searching = true
        searched = true
        defer { searching = false }
        do {
            results = try await AdminAPI.searchUsers(query: search.trimmingCharacters(in: .whitespaces), offset: 0)
        } catch {
            results = []
            toast.show(AdminAPI.isMFAError(error) ? "Vérification en deux étapes requise pour rechercher un utilisateur." : friendlyMessage(error), error: true)
        }
    }

    private func assign(_ candidate: AdminUser) async {
        assigningId = candidate.id
        defer { assigningId = nil }
        do {
            let assignedNumber = try await AdminAPI.assignPersonalFounder(candidate.id)
            let assignedLabel = String(format: "%03d", assignedNumber)
            toast.show("@\(candidate.username) est maintenant fondateur N°\(assignedLabel).")
            search = ""
            results = []
            searched = false
            await load()
        } catch {
            // Reconcile after any server/decoder error: legacy RPCs may have committed
            // but returned no scalar, and the founder list is the authoritative state.
            await load()
            if let committed = founders.first(where: { $0.user_id == candidate.id }),
               let number = committed.founder_number {
                toast.show("@\(candidate.username) est maintenant fondateur N°\(String(format: "%03d", number)).")
            } else {
                toast.show(AdminAPI.isMFAError(error) ? "Vérification en deux étapes requise pour attribuer un numéro de fondateur." : friendlyMessage(error), error: true)
            }
        }
    }
}
