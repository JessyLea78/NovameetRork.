import SwiftUI

/// OWNER-only target search for a founder invitation. It searches real profile
/// records (including UUIDs) and sends only through the recipient-bound server RPC.
struct AdminInviteTargetSection: View {
    let onCreated: () -> Void
    @State private var text = ""
    @State private var results: [AdminUser] = []
    @State private var searching = false
    @State private var inviting: UUID?
    @State private var invited: Set<UUID> = []
    @State private var note = ""
    @State private var message: String?
    @State private var messageIsError = false
    @State private var lastError: Error?

    init(onCreated: @escaping () -> Void = {}) {
        self.onCreated = onCreated
    }

    private var query: InviteSearchQuery { InviteSearchQuery(text) }

    var body: some View {
        Section("Inviter une personne précise") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Nova.secondary)
                    TextField("Nom, pseudo ou identifiant", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { search() }
                    if searching { ProgressView().controlSize(.small) }
                }
                TextField("Note interne (optionnelle)", text: $note)
                    .font(.footnote)
                if let validation = query.validationMessage, !text.isEmpty {
                    Text(validation).font(.caption).foregroundStyle(Nova.secondary)
                }
                Button("Rechercher") { search() }
                    .buttonStyle(.bordered)
                    .disabled(!query.canSearch || searching)
            }

            if let lastError {
                AdminErrorSection(error: lastError) { self.lastError = nil }
            } else if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(messageIsError ? Nova.danger : Nova.cyan)
            }

            ForEach(results) { user in profileRow(user) }
        }
    }

    @ViewBuilder
    private func profileRow(_ user: AdminUser) -> some View {
        HStack(spacing: 10) {
            Avatar(url: user.avatarURL, name: user.username, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(InviteSearchQuery.label(for: user.display_name, username: user.username))
                    .font(.subheadline).lineLimit(1)
                Text(user.id.uuidString.lowercased())
                    .font(.caption2.monospaced()).foregroundStyle(Nova.secondary).lineLimit(1)
            }
            Spacer()
            if invited.contains(user.id) {
                Label("Invité", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(Nova.cyan)
            } else if user.app_role != nil {
                AdminStatusChip(text: "Déjà fondateur", tint: Nova.secondary)
            } else if inviting == user.id {
                ProgressView().controlSize(.small)
            } else {
                Button("Inviter") { invite(user) }
                    .buttonStyle(.borderedProminent)
                    .tint(Nova.cyan)
                    .controlSize(.small)
            }
        }
    }

    private func search() {
        let q = query
        guard q.canSearch else { return }
        searching = true
        message = nil
        lastError = nil
        Task {
            do {
                results = try await AdminAPI.searchUsers(query: q.normalized, offset: 0)
                if results.isEmpty { show("Aucun profil ne correspond à « \(q.normalized) ».", error: false) }
            } catch {
                results = []
                lastError = error
                show(AdminAPI.isMFAError(error)
                     ? "Vérification en deux étapes requise pour rechercher un utilisateur."
                     : friendlyMessage(error), error: true)
            }
            searching = false
        }
    }

    private func invite(_ user: AdminUser) {
        guard user.app_role == nil else { return }
        inviting = user.id
        message = nil
        lastError = nil
        Task {
            do {
                let result = try await AdminAPI.createInvitationForProfile(
                    userId: user.id,
                    note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
                )
                invited.insert(user.id)
                onCreated()
                show("\(result) \(InviteSearchQuery.label(for: user.display_name, username: user.username))", error: false)
            } catch {
                lastError = error
                show(AdminAPI.isMFAError(error)
                     ? "Vérification en deux étapes requise pour créer l’invitation."
                     : friendlyMessage(error), error: true)
            }
            inviting = nil
        }
    }

    private func show(_ text: String, error: Bool) {
        message = text
        messageIsError = error
    }
}
