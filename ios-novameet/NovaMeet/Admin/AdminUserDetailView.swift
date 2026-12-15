import SwiftUI

/// Screen 2 (detail) — one account from `owner_user_detail`:
/// suspend with an optional reason, or lift the suspension.
struct AdminUserDetailView: View {
    let user: AdminUser

    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @State private var detail: AdminUserDetail?
    @State private var loading = true
    @State private var error: Error?
    @State private var reason = ""
    @State private var busy = false
    @State private var showSuspendConfirm = false
    @State private var showUnsuspendConfirm = false

    var body: some View {
        List {
            if let error {
                Section { AdminErrorSection(error: error) { Task { await load() } } }
                    .adminRow()
            } else if loading && detail == nil {
                Section {
                    HStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Chargement du compte…").foregroundStyle(Nova.secondary)
                    }
                }
                .adminRow()
            } else if let detail {
                Section {
                    HStack(spacing: 14) {
                        Avatar(url: detail.avatarURL, name: detail.username, size: 64, ring: true)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(detail.display_name?.isEmpty == false ? detail.display_name! : detail.username)
                                    .font(.headline).foregroundStyle(.white).lineLimit(1)
                                if detail.is_verified == true { VerifiedBadge(size: 15) }
                            }
                            Text("@\(detail.username)").font(.subheadline).foregroundStyle(Nova.secondary)
                            Text(detail.roleText).font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
                            if detail.suspended == true {
                                AdminStatusChip(text: "Compte suspendu", tint: Nova.danger)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                .adminRow()

                Section("Activité") {
                    infoRow("Publications", "\(detail.posts_count ?? 0)")
                    infoRow("Signalements reçus", "\(detail.reports_count ?? 0)")
                    infoRow("Inscrit le", AdminDates.day(detail.created_at))
                    infoRow("Compte vérifié", detail.is_verified == true ? "Oui" : "Non")
                    if let reasonText = detail.suspension_reason, !reasonText.isEmpty {
                        infoRow("Motif de suspension", reasonText)
                    }
                }
                .adminRow()

                Section {
                    Button {
                        Haptics.tap()
                        router.push(.profile(detail.id))
                    } label: {
                        Label("Voir le profil public", systemImage: "person.crop.circle")
                            .foregroundStyle(Nova.cyan)
                    }
                    .adminRow()

                    if detail.app_role == "owner" || detail.is_editorial == true {
                        Text(detail.app_role == "owner"
                             ? "Le compte OWNER ne peut pas être suspendu."
                             : "Un profil officiel / éditorial ne peut pas être suspendu depuis ce centre.")
                            .font(.footnote).foregroundStyle(Nova.secondary)
                            .adminRow()
                    } else if detail.suspended == true {
                        Button(role: .destructive) {
                            showUnsuspendConfirm = true
                        } label: {
                            HStack {
                                Label("Lever la suspension", systemImage: "hands.clapping.fill")
                                Spacer()
                                if busy { ProgressView().tint(.white) }
                            }
                        }
                        .disabled(busy)
                        .adminRow()
                    } else {
                        TextField("Motif de la suspension (optionnel)", text: $reason, axis: .vertical)
                            .foregroundStyle(.white)
                            .lineLimit(1...3)
                        Button(role: .destructive) {
                            showSuspendConfirm = true
                        } label: {
                            HStack {
                                Label("Suspendre le compte", systemImage: "hand.raised.fill")
                                Spacer()
                                if busy { ProgressView().tint(.white) }
                            }
                        }
                        .disabled(busy)
                        .adminRow()
                    }
                } header: {
                    Text("Actions")
                } footer: {
                    Text("La suspension empêche la publication de photos, vidéos, commentaires et messages. Elle est enregistrée côté serveur.")
                }
            } else {
                Section {
                    EmptyState(icon: "person.crop.circle.badge.xmark", title: "Compte introuvable",
                               message: "Ce compte n'existe plus ou n'a pas pu être chargé.")
                }
                .adminRow()
            }
        }
        .adminListStyle()
        .navigationTitle("@\(user.username)")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
        .alert("Suspendre ce compte ?", isPresented: $showSuspendConfirm) {
            Button("Annuler", role: .cancel) {}
            Button("Suspendre", role: .destructive) { Task { await suspend() } }
        } message: {
            Text("@\(user.username) ne pourra plus publier ni envoyer de messages tant que la suspension n'est pas levée.")
        }
        .alert("Lever la suspension ?", isPresented: $showUnsuspendConfirm) {
            Button("Annuler", role: .cancel) {}
            Button("Lever la suspension") { Task { await unsuspend() } }
        } message: {
            Text("@\(user.username) retrouvera immédiatement ses droits de publication.")
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Nova.secondary)
            Spacer()
            Text(value).foregroundStyle(.white).multilineTextAlignment(.trailing)
        }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            detail = try await AdminAPI.userDetail(user.id)
        } catch {
            self.error = error
        }
        loading = false
    }

    private func suspend() async {
        busy = true
        defer { busy = false }
        do {
            let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            try await AdminAPI.suspend(user.id, reason: trimmed.isEmpty ? nil : trimmed)
            toast.show("Compte @\(user.username) suspendu.")
            await load()
        } catch {
            toast.show(AdminAPI.isMFAError(error) ? "Vérification en deux étapes requise pour suspendre un compte." : friendlyMessage(error), error: true)
        }
    }

    private func unsuspend() async {
        busy = true
        defer { busy = false }
        do {
            try await AdminAPI.unsuspend(user.id)
            toast.show("Suspension de @\(user.username) levée.")
            await load()
        } catch {
            toast.show(AdminAPI.isMFAError(error) ? "Vérification en deux étapes requise pour lever une suspension." : friendlyMessage(error), error: true)
        }
    }
}
