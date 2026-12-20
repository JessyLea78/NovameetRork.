import SwiftUI

/// Lot 4 — invitation fondateur adressée à une personne précise.
/// Le mécanisme existant (jeton partageable créé par `AdminInvitationsView`) reste
/// intact : cette section ne fait qu'ajouter une recherche par nom ou identifiant.
struct AdminInviteTargetSection: View {
    @State private var text = ""
    @State private var results: [Profile] = []
    @State private var searching = false
    @State private var inviting: UUID?
    @State private var invited: Set<UUID> = []
    @State private var note = ""
    @State private var message: String?
    @State private var messageIsError = false
    /// Vrai quand la RPC serveur (migration 47) n'est pas encore déployée.
    @State private var unavailable = false

    private var query: InviteSearchQuery { InviteSearchQuery(text) }

    var body: some View {
        Section("Inviter une personne précise") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Nova.secondary)
                    TextField("Nom ou identifiant (@pseudo)", text: $text)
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

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(messageIsError ? Nova.danger : Nova.cyan)
            }

            ForEach(results) { profile in
                profileRow(profile)
            }
        }
    }

    @ViewBuilder
    private func profileRow(_ profile: Profile) -> some View {
        HStack(spacing: 10) {
            Avatar(url: profile.avatarURL, name: profile.displayName ?? profile.username, size: 32)
            Text(InviteSearchQuery.label(for: profile.displayName, username: profile.username))
                .font(.subheadline)
                .lineLimit(1)
            Spacer()
            if invited.contains(profile.id) {
                Label("Invité", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Nova.cyan)
            } else if inviting == profile.id {
                ProgressView().controlSize(.small)
            } else if unavailable {
                Text("Indisponible").font(.caption).foregroundStyle(Nova.secondary)
            } else {
                Button("Inviter") { invite(profile) }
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
        Task {
            do {
                results = try await API.searchProfiles(q.normalized)
                if results.isEmpty {
                    show("Aucun profil ne correspond à « \(q.normalized) ».", error: false)
                }
            } catch {
                show("Recherche impossible pour le moment.", error: true)
            }
            searching = false
        }
    }

    private func invite(_ profile: Profile) {
        inviting = profile.id
        message = nil
        Task {
            do {
                try await AdminAPI.createInvitationForProfile(userId: profile.id, note: note.isEmpty ? nil : note)
                invited.insert(profile.id)
                show("Invitation créée pour \(InviteSearchQuery.label(for: profile.displayName, username: profile.username)).", error: false)
            } catch {
                let text = error.localizedDescription
                if ServerFeature.isMissingServerObject(text) {
                    unavailable = true
                    show(ServerFeature.inviteUnavailableMessage, error: false)
                } else {
                    show(text, error: true)
                }
            }
            inviting = nil
        }
    }

    private func show(_ text: String, error: Bool) {
        message = text
        messageIsError = error
    }
}
