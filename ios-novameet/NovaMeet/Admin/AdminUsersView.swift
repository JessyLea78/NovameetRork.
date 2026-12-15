import SwiftUI

/// Screen 2 — user search (`owner_search_users`), newest first, 30 per page.
/// Tapping a row opens AdminUserDetailView.
struct AdminUsersView: View {
    @Environment(ToastCenter.self) private var toast
    @State private var query = ""
    @State private var users: [AdminUser] = []
    @State private var offset = 0
    @State private var loading = true
    @State private var loadingMore = false
    @State private var error: Error?

    var body: some View {
        List {
            if let error {
                Section { AdminErrorSection(error: error) { Task { await load(reset: true) } } }
                    .adminRow()
            } else if loading && users.isEmpty {
                Section {
                    HStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Chargement des utilisateurs…").foregroundStyle(Nova.secondary)
                    }
                }
                .adminRow()
            } else if users.isEmpty {
                Section {
                    EmptyState(
                        icon: "person.magnifyingglass",
                        title: query.isEmpty ? "Aucun utilisateur" : "Aucun résultat",
                        message: query.isEmpty
                            ? "Le serveur ne renvoie encore aucun compte."
                            : "Aucun nom d'utilisateur ne correspond à « \(query) ». Vérifiez l'orthographe et réessayez.")
                }
                .adminRow()
            } else {
                Section {
                    ForEach(users) { user in
                        NavigationLink { AdminUserDetailView(user: user) } label: {
                            userRow(user)
                        }
                        .adminRow()
                    }
                    if users.count >= 30 {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack {
                                Text("Charger plus d'utilisateurs").foregroundStyle(Nova.cyan)
                                Spacer()
                                if loadingMore { ProgressView().tint(.white) }
                            }
                        }
                        .disabled(loadingMore)
                        .adminRow()
                    }
                } header: {
                    Text(query.isEmpty ? "Utilisateurs récents" : "Résultats pour « \(query) »")
                }
            }
        }
        .adminListStyle()
        .navigationTitle("Utilisateurs")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher un nom d'utilisateur")
        .onSubmit(of: .search) { Task { await load(reset: true) } }
        .onChange(of: query) { _, _ in
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                if !Task.isCancelled { await load(reset: true) }
            }
        }
        .refreshable { await load(reset: true) }
        .task { await load(reset: true) }
    }

    private func userRow(_ user: AdminUser) -> some View {
        HStack(spacing: 12) {
            Avatar(url: user.avatarURL, name: user.username, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(user.display_name?.isEmpty == false ? user.display_name! : user.username)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    if user.is_verified == true { VerifiedBadge(size: 13) }
                    if user.suspended == true {
                        AdminStatusChip(text: "Suspendu", tint: Nova.danger)
                    }
                }
                Text("@\(user.username) · \(user.roleText)")
                    .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                Text("\(user.posts_count ?? 0) publication(s) · Inscrit le \(AdminDates.day(user.created_at))")
                    .font(.caption2).foregroundStyle(Nova.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Nova.secondary)
        }
        .padding(.vertical, 4)
    }

    private func load(reset: Bool) async {
        if reset { offset = 0; loading = true; error = nil }
        do {
            let rows = try await AdminAPI.searchUsers(query: query.trimmingCharacters(in: .whitespaces), offset: 0)
            users = rows
            offset = rows.count
            if reset { error = nil }
        } catch {
            if reset {
                self.error = error
                if AdminAPI.isMFAError(error) { users = [] }
            } else {
                toast.show("Chargement impossible : \(friendlyMessage(error))", error: true)
            }
        }
        loading = false
    }

    private func loadMore() async {
        loadingMore = true
        defer { loadingMore = false }
        do {
            let rows = try await AdminAPI.searchUsers(query: query.trimmingCharacters(in: .whitespaces), offset: offset)
            users.append(contentsOf: rows)
            offset += rows.count
        } catch {
            toast.show(friendlyMessage(error), error: true)
        }
    }
}
